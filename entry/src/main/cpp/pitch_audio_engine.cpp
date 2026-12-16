#include "pitch_audio_engine.h"
#include "wsola_stretcher.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <fcntl.h>
#include <sys/stat.h>
#include <thread>
#include <unistd.h>
#include <vector>

#include <hilog/log.h>
#include <multimedia/native_audio_channel_layout.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcodec_audiocodec.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avdemuxer.h>
#include <multimedia/player_framework/native_averrors.h>
#include <multimedia/player_framework/native_avformat.h>
#include <multimedia/player_framework/native_avsource.h>
#include <ohaudio/native_audiorenderer.h>
#include <ohaudio/native_audiostreambuilder.h>
#include <ohaudio/native_audiostream_base.h>

namespace balabala_pitch {

namespace {

constexpr unsigned int kLogDomain = 0xD00B111;
constexpr const char* kLogTag = "BalaPitchAudio";

constexpr int64_t kCodecQueryTimeoutUs = 15000;     // 15 ms per poll
constexpr int32_t kMaxCodecTimeouts = 120;          // ~1.8 s watchdog during active decode
constexpr int32_t kRingCapacityMs = 1200;           // 1.2 s ring buffer capacity
constexpr int32_t kPrerollTargetMs = 110;           // ~110 ms stretched PCM pre-roll
constexpr int32_t kDecodeHighWaterMs = 240;         // throttle decode above 240 ms buffered (snappy speed switch)
constexpr int32_t kFadeInMs = 6;                    // 6 ms click-free fade-in ramp
constexpr double kSyncWallDeadbandMs = 35.0;        // <= 35 ms wall-clock A/V offset: zero adjustment
constexpr double kSyncWallHardResyncMs = 350.0;     // > 350 ms wall-clock offset: hard demuxer seek
constexpr double kSyncMaxCorrection = 0.05;         // +/- 5% gentle pitch-invariant tempo nudge
constexpr int64_t kResyncCooldownMs = 1500;         // avoid seek chatter under high speed or network jitter
constexpr int64_t kMaxSkipAheadFramesLimit = 48000 * 6; // safety cap when skipping pre-seek frames

int64_t MonotonicNowMs() {
    const auto now = std::chrono::steady_clock::now().time_since_epoch();
    return std::chrono::duration_cast<std::chrono::milliseconds>(now).count();
}

int16_t ClampS16(int32_t v) {
    if (v > 32767) return 32767;
    if (v < -32768) return -32768;
    return static_cast<int16_t>(v);
}

int16_t FloatToS16(float f) {
    if (f >= 1.0f) return 32767;
    if (f <= -1.0f) return -32768;
    return static_cast<int16_t>(std::lrintf(f * 32767.0f));
}

void AppendDecodedPcmAsS16(
    const uint8_t* data,
    int32_t sizeBytes,
    int32_t sampleFormat,
    int32_t srcChannels,
    int32_t dstChannels,
    int32_t decimateFactor,
    std::vector<int16_t>& outBuf
) {
    if (data == nullptr || sizeBytes <= 0 || srcChannels <= 0 || dstChannels <= 0) {
        return;
    }

    int32_t bytesPerSample = 2;
    if (sampleFormat == SAMPLE_U8) {
        bytesPerSample = 1;
    } else if (sampleFormat == SAMPLE_S24LE) {
        bytesPerSample = 3;
    } else if (sampleFormat == SAMPLE_S32LE || sampleFormat == SAMPLE_F32LE) {
        bytesPerSample = 4;
    } else {
        bytesPerSample = 2;
    }

    const int32_t frameBytes = bytesPerSample * srcChannels;
    if (frameBytes <= 0) {
        return;
    }
    const int32_t totalFrames = sizeBytes / frameBytes;
    if (totalFrames <= 0) {
        return;
    }

    const int32_t step = (decimateFactor >= 2) ? 2 : 1;
    if (step == 1 && sampleFormat == SAMPLE_S16LE && srcChannels == dstChannels &&
        (srcChannels == 1 || srcChannels == 2)) {
        const auto* s16 = reinterpret_cast<const int16_t*>(data);
        const size_t sampleCount = static_cast<size_t>(totalFrames) * static_cast<size_t>(srcChannels);
        outBuf.insert(outBuf.end(), s16, s16 + sampleCount);
        return;
    }

    auto readSampleS16 = [&](int32_t frameIdx, int32_t ch) -> int16_t {
        const uint8_t* p = data + static_cast<size_t>(frameIdx) * frameBytes + static_cast<size_t>(ch) * bytesPerSample;
        if (sampleFormat == SAMPLE_U8) {
            return static_cast<int16_t>((static_cast<int32_t>(p[0]) - 128) << 8);
        }
        if (sampleFormat == SAMPLE_S24LE) {
            int32_t v = static_cast<int32_t>(p[0]) |
                        (static_cast<int32_t>(p[1]) << 8) |
                        (static_cast<int32_t>(static_cast<int8_t>(p[2])) << 16);
            return ClampS16(v >> 8);
        }
        if (sampleFormat == SAMPLE_S32LE) {
            int32_t v = 0;
            std::memcpy(&v, p, sizeof(int32_t));
            return ClampS16(v >> 16);
        }
        if (sampleFormat == SAMPLE_F32LE) {
            float f = 0.0f;
            std::memcpy(&f, p, sizeof(float));
            return FloatToS16(f);
        }
        int16_t s = 0;
        std::memcpy(&s, p, sizeof(int16_t));
        return s;
    };

    auto emitFrame = [&](int32_t frameIdx, int16_t& outL, int16_t& outR) {
        if (srcChannels == 1) {
            outL = readSampleS16(frameIdx, 0);
            outR = outL;
        } else if (srcChannels == 2) {
            outL = readSampleS16(frameIdx, 0);
            outR = readSampleS16(frameIdx, 1);
        } else if (srcChannels >= 6) {
            // Standard 5.1+ (FL, FR, FC, LFE, BL, BR) downmix to stereo
            const int32_t fl = readSampleS16(frameIdx, 0);
            const int32_t fr = readSampleS16(frameIdx, 1);
            const int32_t fc = readSampleS16(frameIdx, 2);
            const int32_t bl = readSampleS16(frameIdx, 4);
            const int32_t br = readSampleS16(frameIdx, 5);
            outL = ClampS16((fl * 100 + fc * 71 + bl * 71) / 170);
            outR = ClampS16((fr * 100 + fc * 71 + br * 71) / 170);
        } else {
            int32_t sumL = 0;
            int32_t sumR = 0;
            int32_t cntL = 0;
            int32_t cntR = 0;
            for (int32_t c = 0; c < srcChannels; ++c) {
                if ((c & 1) == 0) {
                    sumL += readSampleS16(frameIdx, c);
                    cntL++;
                } else {
                    sumR += readSampleS16(frameIdx, c);
                    cntR++;
                }
            }
            outL = cntL > 0 ? ClampS16(sumL / cntL) : 0;
            outR = cntR > 0 ? ClampS16(sumR / cntR) : outL;
        }
    };

    outBuf.reserve(outBuf.size() + static_cast<size_t>((totalFrames / step) * dstChannels));
    for (int32_t f = 0; f + step - 1 < totalFrames; f += step) {
        int16_t l0 = 0;
        int16_t r0 = 0;
        emitFrame(f, l0, r0);
        if (step == 2) {
            int16_t l1 = 0;
            int16_t r1 = 0;
            emitFrame(f + 1, l1, r1);
            l0 = static_cast<int16_t>((static_cast<int32_t>(l0) + static_cast<int32_t>(l1)) / 2);
            r0 = static_cast<int16_t>((static_cast<int32_t>(r0) + static_cast<int32_t>(r1)) / 2);
        }
        if (dstChannels == 1) {
            outBuf.push_back(l0);
        } else {
            outBuf.push_back(l0);
            outBuf.push_back(r0);
        }
    }
}

class PcmRingBuffer {
public:
    void Configure(int32_t capacityFrames, int32_t channels) {
        channels_ = (channels == 1) ? 1 : 2;
        capacityFrames_ = std::max(1024, capacityFrames);
        data_.assign(static_cast<size_t>(capacityFrames_) * static_cast<size_t>(channels_), 0);
        Clear();
    }

    void Clear() {
        readPos_ = 0;
        writePos_ = 0;
        sizeFrames_ = 0;
        tailMediaUs_ = 0;
        tailTempo_ = 1.0;
        hasTailPts_ = false;
    }

    int32_t AvailableFrames() const { return sizeFrames_; }
    int32_t FreeFrames() const { return capacityFrames_ - sizeFrames_; }
    int32_t Channels() const { return channels_; }

    int32_t Write(const int16_t* src, int32_t frames, int64_t endMediaUs, double tempo) {
        if (src == nullptr || frames <= 0 || capacityFrames_ <= 0) {
            return 0;
        }
        const int32_t toWrite = std::min(frames, FreeFrames());
        if (toWrite <= 0) {
            return 0;
        }
        const int32_t firstPart = std::min(toWrite, capacityFrames_ - writePos_);
        const int32_t secondPart = toWrite - firstPart;

        std::memcpy(
            data_.data() + static_cast<size_t>(writePos_) * static_cast<size_t>(channels_),
            src,
            static_cast<size_t>(firstPart) * static_cast<size_t>(channels_) * sizeof(int16_t)
        );
        if (secondPart > 0) {
            std::memcpy(
                data_.data(),
                src + static_cast<size_t>(firstPart) * static_cast<size_t>(channels_),
                static_cast<size_t>(secondPart) * static_cast<size_t>(channels_) * sizeof(int16_t)
            );
        }
        writePos_ = (writePos_ + toWrite) % capacityFrames_;
        sizeFrames_ += toWrite;
        if (endMediaUs >= 0) {
            tailMediaUs_ = endMediaUs;
            tailTempo_ = tempo;
            hasTailPts_ = true;
        }
        return toWrite;
    }

    int32_t Read(int16_t* dst, int32_t maxFrames) {
        if (dst == nullptr || maxFrames <= 0 || sizeFrames_ <= 0) {
            return 0;
        }
        const int32_t toRead = std::min(maxFrames, sizeFrames_);
        const int32_t firstPart = std::min(toRead, capacityFrames_ - readPos_);
        const int32_t secondPart = toRead - firstPart;

        std::memcpy(
            dst,
            data_.data() + static_cast<size_t>(readPos_) * static_cast<size_t>(channels_),
            static_cast<size_t>(firstPart) * static_cast<size_t>(channels_) * sizeof(int16_t)
        );
        if (secondPart > 0) {
            std::memcpy(
                dst + static_cast<size_t>(firstPart) * static_cast<size_t>(channels_),
                data_.data(),
                static_cast<size_t>(secondPart) * static_cast<size_t>(channels_) * sizeof(int16_t)
            );
        }
        readPos_ = (readPos_ + toRead) % capacityFrames_;
        sizeFrames_ -= toRead;
        return toRead;
    }

    int32_t DropFront(int32_t frames) {
        if (frames <= 0 || sizeFrames_ <= 0) {
            return 0;
        }
        const int32_t toDrop = std::min(frames, sizeFrames_);
        readPos_ = (readPos_ + toDrop) % capacityFrames_;
        sizeFrames_ -= toDrop;
        return toDrop;
    }

    bool EstimateHeadMediaUs(int32_t sampleRate, double hwLatencyMs, int64_t& outMediaUs) const {
        if (!hasTailPts_ || sampleRate <= 0) {
            return false;
        }
        const double bufferedOutUs = (static_cast<double>(sizeFrames_) * 1000000.0) / static_cast<double>(sampleRate);
        const double latencyUs = hwLatencyMs * 1000.0;
        const double estUs = static_cast<double>(tailMediaUs_) - (bufferedOutUs + latencyUs) * tailTempo_;
        outMediaUs = estUs > 0.0 ? static_cast<int64_t>(std::llround(estUs)) : 0;
        return true;
    }

private:
    int32_t channels_ = 2;
    int32_t capacityFrames_ = 0;
    int32_t readPos_ = 0;
    int32_t writePos_ = 0;
    int32_t sizeFrames_ = 0;
    int64_t tailMediaUs_ = 0;
    double tailTempo_ = 1.0;
    bool hasTailPts_ = false;
    std::vector<int16_t> data_;
};

class StreamRun : public std::enable_shared_from_this<StreamRun> {
public:
    StreamRun(
        int32_t sessionId,
        std::string uri,
        int64_t startPosMs,
        double speed,
        float volume,
        int32_t usageMode
    ) : sessionId_(sessionId),
        uri_(std::move(uri)),
        initialStartPosMs_(std::max<int64_t>(0, startPosMs)),
        targetSpeed_(ClampSpeed(speed)),
        volume_(ClampVolume(volume)),
        usageMode_(usageMode) {}

    ~StreamRun() {
        // WorkerLoop always releases all native resources before thread exit
    }

    void Start() {
        auto self = shared_from_this();
        std::thread([self]() {
            self->WorkerLoop();
        }).detach();
    }

    void RequestStop() {
        mutedForStop_.store(true, std::memory_order_release);
        stopRequested_.store(true, std::memory_order_release);
        cv_.notify_all();
    }

    void SetPlaying(bool playing) {
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            desiredPlaying_ = playing;
            if (playing) {
                interruptedBySystem_ = false;
            }
        }
        rendererShouldPlay_.store(playing, std::memory_order_release);
        cv_.notify_all();
    }

    void SetSpeed(double speed) {
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            targetSpeed_ = ClampSpeed(speed);
        }
        cv_.notify_all();
    }

    void SetVolume(float volume) {
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            volume_ = ClampVolume(volume);
            volumeDirty_ = true;
        }
        cv_.notify_all();
    }

    void Seek(int64_t targetMs) {
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            pendingSeekMs_ = std::max<int64_t>(0, targetMs);
        }
        cv_.notify_all();
    }

    void SyncMasterTime(int64_t masterPosMs, bool masterPlaying) {
        const int64_t nowMs = MonotonicNowMs();
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            hasMasterSync_ = true;
            lastMasterPosMs_ = std::max<int64_t>(0, masterPosMs);
            lastMasterWallMs_ = nowMs;
            masterPlaying_ = masterPlaying;
        }
        cv_.notify_all();
    }

    PitchAudioStatus GetStatus() {
        std::lock_guard<std::mutex> lock(statusMutex_);
        return status_;
    }

private:
    static double ClampSpeed(double s) {
        if (!std::isfinite(s) || s <= 0.0) {
            return 1.0;
        }
        return std::max(0.5, std::min(3.0, s));
    }

    static float ClampVolume(float v) {
        if (!std::isfinite(v)) {
            return 1.0f;
        }
        return std::max(0.0f, std::min(1.0f, v));
    }

    void UpdateStatus(
        PitchAudioState state,
        bool ready,
        bool healthy,
        int64_t posMs,
        int64_t driftMs,
        const std::string& err = ""
    ) {
        std::lock_guard<std::mutex> lock(statusMutex_);
        status_.state = state;
        status_.ready = ready;
        status_.healthy = healthy;
        if (posMs >= 0) {
            status_.positionMs = posMs;
        }
        status_.driftMs = driftMs;
        status_.sampleRate = outSampleRate_;
        status_.channels = outChannels_;
        if (!err.empty()) {
            status_.error = err;
        }
    }

    static int32_t OnRendererWriteDataLegacy(
        OH_AudioRenderer* /*renderer*/,
        void* userData,
        void* audioData,
        int32_t audioDataSize
    ) {
        if (audioData == nullptr || audioDataSize <= 0) {
            return 0;
        }
        auto* self = static_cast<StreamRun*>(userData);
        if (self == nullptr ||
            self->mutedForStop_.load(std::memory_order_acquire) ||
            !self->rendererShouldPlay_.load(std::memory_order_acquire)) {
            std::memset(audioData, 0, static_cast<size_t>(audioDataSize));
            return 0;
        }
        self->FillAudioCallbackBuffer(static_cast<int16_t*>(audioData), audioDataSize);
        return 0;
    }

    static int32_t OnRendererErrorLegacy(
        OH_AudioRenderer* /*renderer*/,
        void* userData,
        OH_AudioStream_Result error
    ) {
        auto* self = static_cast<StreamRun*>(userData);
        if (self == nullptr) {
            return 0;
        }
        OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
            "OH_AudioRenderer error sid=%{public}d err=%{public}d", self->sessionId_, static_cast<int32_t>(error));
        self->rendererErrored_.store(true, std::memory_order_release);
        self->cv_.notify_all();
        return 0;
    }

    static int32_t OnRendererInterruptLegacy(
        OH_AudioRenderer* /*renderer*/,
        void* userData,
        OH_AudioInterrupt_ForceType type,
        OH_AudioInterrupt_Hint hint
    ) {
        auto* self = static_cast<StreamRun*>(userData);
        if (self == nullptr) {
            return 0;
        }
        OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
            "OH_AudioRenderer interrupt sid=%{public}d type=%{public}d hint=%{public}d",
            self->sessionId_, static_cast<int32_t>(type), static_cast<int32_t>(hint));
        if (type == AUDIOSTREAM_INTERRUPT_FORCE &&
            (hint == AUDIOSTREAM_INTERRUPT_HINT_PAUSE || hint == AUDIOSTREAM_INTERRUPT_HINT_STOP)) {
            {
                std::lock_guard<std::mutex> lock(self->ctrlMutex_);
                self->interruptedBySystem_ = true;
            }
            self->rendererShouldPlay_.store(false, std::memory_order_release);
            self->cv_.notify_all();
        }
        return 0;
    }

    void FillAudioCallbackBuffer(int16_t* dst, int32_t byteLen) {
        const int32_t ch = std::max(1, outChannels_);
        const int32_t bytesPerFrame = ch * static_cast<int32_t>(sizeof(int16_t));
        const int32_t reqFrames = byteLen / bytesPerFrame;
        if (reqFrames <= 0) {
            return;
        }

        int32_t gotFrames = 0;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            gotFrames = ring_.Read(dst, reqFrames);
        }

        if (gotFrames < reqFrames) {
            const size_t zeroOffset = static_cast<size_t>(gotFrames) * static_cast<size_t>(ch);
            const size_t zeroCount = static_cast<size_t>(reqFrames - gotFrames) * static_cast<size_t>(ch);
            std::memset(dst + zeroOffset, 0, zeroCount * sizeof(int16_t));
            if (gotFrames == 0) {
                fadeInCursor_ = 0;
                fadeInActive_ = true;
            }
        }

        if (fadeInActive_ && gotFrames > 0) {
            const int32_t rampLen = std::max(1, fadeInTotalFrames_);
            for (int32_t f = 0; f < gotFrames && fadeInCursor_ < rampLen; ++f, ++fadeInCursor_) {
                const float gain = static_cast<float>(fadeInCursor_) / static_cast<float>(rampLen);
                if (ch == 2) {
                    const size_t idx = static_cast<size_t>(f) * 2U;
                    dst[idx] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[idx]) * gain));
                    dst[idx + 1U] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[idx + 1U]) * gain));
                } else {
                    dst[f] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[f]) * gain));
                }
            }
            if (fadeInCursor_ >= rampLen) {
                fadeInActive_ = false;
            }
        }

        if (gotFrames > 0) {
            cv_.notify_one();
        }
    }

    bool OpenSourceAndDecoder(std::string& outErr) {
        if (uri_.empty()) {
            outErr = "empty_uri";
            return false;
        }

        bool isLocalFile = false;
        std::string localPath;
        if (uri_.rfind("file://", 0) == 0) {
            isLocalFile = true;
            localPath = uri_.substr(7);
        } else if (!uri_.empty() && uri_[0] == '/') {
            isLocalFile = true;
            localPath = uri_;
        }

        if (isLocalFile) {
            srcFd_ = open(localPath.c_str(), O_RDONLY);
            if (srcFd_ < 0) {
                outErr = "open_local_fd_failed";
                return false;
            }
            struct stat st {};
            if (fstat(srcFd_, &st) != 0 || st.st_size < 16) {
                outErr = "local_stat_invalid";
                return false;
            }
            source_ = OH_AVSource_CreateWithFD(srcFd_, 0, static_cast<int64_t>(st.st_size));
        } else {
            std::vector<char> uriBuf(uri_.begin(), uri_.end());
            uriBuf.push_back('\0');
            source_ = OH_AVSource_CreateWithURI(uriBuf.data());
        }

        if (source_ == nullptr) {
            outErr = "create_avsource_failed";
            return false;
        }
        if (stopRequested_.load(std::memory_order_acquire)) {
            outErr = "stopped";
            return false;
        }

        OH_AVFormat* srcFmt = OH_AVSource_GetSourceFormat(source_);
        if (srcFmt == nullptr) {
            outErr = "get_source_format_failed";
            return false;
        }
        int32_t trackCount = 0;
        OH_AVFormat_GetIntValue(srcFmt, OH_MD_KEY_TRACK_COUNT, &trackCount);
        OH_AVFormat_GetLongValue(srcFmt, OH_MD_KEY_DURATION, &sourceDurationUs_);
        OH_AVFormat_Destroy(srcFmt);

        std::string srcMime;
        int32_t srcSampleRate = 44100;
        int32_t srcChannels = 2;
        int64_t srcChannelLayout = CH_LAYOUT_STEREO;
        int64_t srcBitrate = 0;
        int32_t srcIsAdts = 0;
        bool hasSrcIsAdts = false;
        std::vector<uint8_t> srcCodecConfig;

        for (int32_t i = 0; i < trackCount; ++i) {
            OH_AVFormat* tf = OH_AVSource_GetTrackFormat(source_, static_cast<uint32_t>(i));
            if (tf == nullptr) {
                continue;
            }
            int32_t trackType = -1;
            OH_AVFormat_GetIntValue(tf, OH_MD_KEY_TRACK_TYPE, &trackType);
            if (trackType == MEDIA_TYPE_AUD) {
                audioTrackIdx_ = i;
                const char* mimePtr = nullptr;
                if (OH_AVFormat_GetStringValue(tf, OH_MD_KEY_CODEC_MIME, &mimePtr) && mimePtr != nullptr) {
                    srcMime = mimePtr;
                }
                OH_AVFormat_GetIntValue(tf, OH_MD_KEY_AUD_SAMPLE_RATE, &srcSampleRate);
                OH_AVFormat_GetIntValue(tf, OH_MD_KEY_AUD_CHANNEL_COUNT, &srcChannels);
                if (!OH_AVFormat_GetLongValue(tf, OH_MD_KEY_CHANNEL_LAYOUT, &srcChannelLayout) || srcChannelLayout <= 0) {
                    srcChannelLayout = (srcChannels == 1) ? CH_LAYOUT_MONO : CH_LAYOUT_STEREO;
                }
                OH_AVFormat_GetLongValue(tf, OH_MD_KEY_BITRATE, &srcBitrate);
                if (OH_AVFormat_GetIntValue(tf, OH_MD_KEY_AAC_IS_ADTS, &srcIsAdts)) {
                    hasSrcIsAdts = true;
                }
                uint8_t* cfgAddr = nullptr;
                size_t cfgSize = 0;
                if (OH_AVFormat_GetBuffer(tf, OH_MD_KEY_CODEC_CONFIG, &cfgAddr, &cfgSize) &&
                    cfgAddr != nullptr && cfgSize > 0 && cfgSize <= 1024) {
                    srcCodecConfig.assign(cfgAddr, cfgAddr + cfgSize);
                }
                OH_AVFormat_Destroy(tf);
                break;
            }
            OH_AVFormat_Destroy(tf);
        }

        if (audioTrackIdx_ < 0 || srcMime.empty()) {
            outErr = "no_audio_track";
            return false;
        }

        demuxer_ = OH_AVDemuxer_CreateWithSource(source_);
        if (demuxer_ == nullptr) {
            outErr = "create_demuxer_failed";
            return false;
        }
        if (OH_AVDemuxer_SelectTrackByID(demuxer_, static_cast<uint32_t>(audioTrackIdx_)) != AV_ERR_OK) {
            outErr = "select_audio_track_failed";
            return false;
        }

        if (initialStartPosMs_ > 20) {
            OH_AVErrCode skRet = OH_AVDemuxer_SeekToTime(demuxer_, initialStartPosMs_, SEEK_MODE_PREVIOUS_SYNC);
            if (skRet != AV_ERR_OK) {
                OH_AVDemuxer_SeekToTime(demuxer_, initialStartPosMs_, SEEK_MODE_CLOSEST_SYNC);
            }
            skipBeforeUs_ = std::max<int64_t>(0, (initialStartPosMs_ - 15) * 1000LL);
            skippedPreSeekFrames_ = 0;
        }

        decoder_ = OH_AudioCodec_CreateByMime(srcMime.c_str(), false);
        if (decoder_ == nullptr) {
            outErr = "create_decoder_failed:" + srcMime;
            return false;
        }

        OH_AVFormat* decFmt = OH_AVFormat_Create();
        if (decFmt == nullptr) {
            outErr = "alloc_dec_fmt_failed";
            return false;
        }
        decSampleRate_ = srcSampleRate > 0 ? srcSampleRate : 44100;
        decChannels_ = srcChannels > 0 ? srcChannels : 2;
        decSampleFormat_ = SAMPLE_S16LE;

        OH_AVFormat_SetIntValue(decFmt, OH_MD_KEY_AUD_SAMPLE_RATE, decSampleRate_);
        OH_AVFormat_SetIntValue(decFmt, OH_MD_KEY_AUD_CHANNEL_COUNT, decChannels_);
        OH_AVFormat_SetLongValue(decFmt, OH_MD_KEY_CHANNEL_LAYOUT, srcChannelLayout);
        OH_AVFormat_SetIntValue(decFmt, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, SAMPLE_S16LE);
        OH_AVFormat_SetIntValue(decFmt, OH_MD_KEY_ENABLE_SYNC_MODE, 1);
        if (srcBitrate > 0) {
            OH_AVFormat_SetLongValue(decFmt, OH_MD_KEY_BITRATE, srcBitrate);
        }
        if (!srcCodecConfig.empty()) {
            OH_AVFormat_SetBuffer(decFmt, OH_MD_KEY_CODEC_CONFIG, srcCodecConfig.data(), srcCodecConfig.size());
        }
        if (srcMime == OH_AVCODEC_MIMETYPE_AUDIO_AAC) {
            OH_AVFormat_SetIntValue(decFmt, OH_MD_KEY_AAC_IS_ADTS, (hasSrcIsAdts && srcIsAdts > 0) ? 1 : 0);
        }

        OH_AVErrCode cfgRet = OH_AudioCodec_Configure(decoder_, decFmt);
        OH_AVFormat_Destroy(decFmt);
        if (cfgRet != AV_ERR_OK) {
            outErr = "configure_decoder_failed:" + std::to_string(cfgRet);
            return false;
        }
        if (OH_AudioCodec_Prepare(decoder_) != AV_ERR_OK || OH_AudioCodec_Start(decoder_) != AV_ERR_OK) {
            outErr = "start_decoder_failed";
            return false;
        }

        OH_LOG_Print(
            LOG_APP,
            LOG_INFO,
            kLogDomain,
            kLogTag,
            "Opened sid=%{public}d mime=%{public}s sr=%{public}d ch=%{public}d startMs=%{public}lld",
            sessionId_,
            srcMime.c_str(),
            decSampleRate_,
            decChannels_,
            static_cast<long long>(initialStartPosMs_)
        );
        return true;
    }

    void RefreshDecoderOutputFormat() {
        if (decoder_ == nullptr) {
            return;
        }
        OH_AVFormat* desc = OH_AudioCodec_GetOutputDescription(decoder_);
        if (desc == nullptr) {
            return;
        }
        int32_t sr = 0;
        int32_t ch = 0;
        int32_t sf = 0;
        if (OH_AVFormat_GetIntValue(desc, OH_MD_KEY_AUD_SAMPLE_RATE, &sr) && sr > 0) {
            decSampleRate_ = sr;
        }
        if (OH_AVFormat_GetIntValue(desc, OH_MD_KEY_AUD_CHANNEL_COUNT, &ch) && ch > 0) {
            decChannels_ = ch;
        }
        if (OH_AVFormat_GetIntValue(desc, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, &sf)) {
            decSampleFormat_ = sf;
        }
        OH_AVFormat_Destroy(desc);
    }

    bool EnsureOutputPipelineReady(std::string& outErr) {
        if (outputPipelineReady_) {
            return true;
        }
        RefreshDecoderOutputFormat();

        if (decSampleRate_ == 96000) {
            outSampleRate_ = 48000;
            decimateFactor_ = 2;
        } else if (decSampleRate_ == 88200) {
            outSampleRate_ = 44100;
            decimateFactor_ = 2;
        } else if (decSampleRate_ >= 8000 && decSampleRate_ <= 48000) {
            outSampleRate_ = decSampleRate_;
            decimateFactor_ = 1;
        } else {
            outSampleRate_ = 48000;
            decimateFactor_ = 1;
        }
        outChannels_ = (decChannels_ == 1) ? 1 : 2;
        fadeInTotalFrames_ = std::max(64, (outSampleRate_ * kFadeInMs) / 1000);
        fadeInCursor_ = 0;
        fadeInActive_ = true;

        stretcher_.Configure(outSampleRate_, outChannels_);
        double initSpeed = 1.0;
        float initVol = 1.0f;
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            initSpeed = targetSpeed_;
            initVol = volume_;
            volumeDirty_ = false;
        }
        effectiveTempo_ = initSpeed;
        stretcher_.SetTempo(effectiveTempo_);

        const int32_t ringCapFrames = (outSampleRate_ * kRingCapacityMs) / 1000;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            ring_.Configure(ringCapFrames, outChannels_);
        }

        OH_AudioStreamBuilder* builder = nullptr;
        if (OH_AudioStreamBuilder_Create(&builder, AUDIOSTREAM_TYPE_RENDERER) != AUDIOSTREAM_SUCCESS ||
            builder == nullptr) {
            outErr = "create_audio_builder_failed";
            return false;
        }

        OH_AudioStreamBuilder_SetSamplingRate(builder, outSampleRate_);
        OH_AudioStreamBuilder_SetChannelCount(builder, outChannels_);
        OH_AudioStreamBuilder_SetChannelLayout(
            builder,
            outChannels_ == 1 ? CH_LAYOUT_MONO : CH_LAYOUT_STEREO
        );
        OH_AudioStreamBuilder_SetSampleFormat(builder, AUDIOSTREAM_SAMPLE_S16LE);
        OH_AudioStreamBuilder_SetEncodingType(builder, AUDIOSTREAM_ENCODING_TYPE_RAW);
        OH_AudioStreamBuilder_SetLatencyMode(builder, AUDIOSTREAM_LATENCY_MODE_NORMAL);
        OH_AudioStreamBuilder_SetRendererInfo(
            builder,
            usageMode_ == 1 ? AUDIOSTREAM_USAGE_MUSIC : AUDIOSTREAM_USAGE_MOVIE
        );
        // SHARE mode shares audio focus with AVPlayer in the same process so they never interrupt each other.
        // Use API 10/12 OHAudio symbols exclusively (avoid API 23 OH_AudioRenderer_GetLatency) so libvr_render.so
        // loads cleanly across all HarmonyOS NEXT 5.x/6.x devices and emulators.
        OH_AudioStreamBuilder_SetRendererInterruptMode(builder, AUDIOSTREAM_INTERRUPT_MODE_SHARE);
        OH_AudioRenderer_Callbacks callbacks {};
        callbacks.OH_AudioRenderer_OnWriteData = OnRendererWriteDataLegacy;
        callbacks.OH_AudioRenderer_OnStreamEvent = nullptr;
        callbacks.OH_AudioRenderer_OnInterruptEvent = OnRendererInterruptLegacy;
        callbacks.OH_AudioRenderer_OnError = OnRendererErrorLegacy;
        OH_AudioStreamBuilder_SetRendererCallback(builder, callbacks, this);

        OH_AudioStream_Result genRet = OH_AudioStreamBuilder_GenerateRenderer(builder, &renderer_);
        OH_AudioStreamBuilder_Destroy(builder);
        if (genRet != AUDIOSTREAM_SUCCESS || renderer_ == nullptr) {
            outErr = "generate_renderer_failed:" + std::to_string(static_cast<int32_t>(genRet));
            return false;
        }

        OH_AudioRenderer_SetVolume(renderer_, initVol);
        rendererLatencyMs_ = 45.0;

        // Explicitly NEVER call OH_AudioRenderer_SetSpeed so HarmonyOS AudioSpeed/libsonic is completely bypassed.
        OH_LOG_Print(
            LOG_APP,
            LOG_INFO,
            kLogDomain,
            kLogTag,
            "WSOLA renderer ready sid=%{public}d sr=%{public}d ch=%{public}d speed=%.2f usage=%{public}d latMs=%.0f nativeRate=1.0x",
            sessionId_,
            outSampleRate_,
            outChannels_,
            initSpeed,
            usageMode_,
            rendererLatencyMs_
        );

        outputPipelineReady_ = true;
        return true;
    }

    void PerformSeekLocked(int64_t targetMs) {
        if (demuxer_ == nullptr || decoder_ == nullptr) {
            return;
        }
        if (renderer_ != nullptr && rendererRunning_) {
            OH_AudioRenderer_Pause(renderer_);
            OH_AudioRenderer_Flush(renderer_);
            rendererRunning_ = false;
        }
        OH_AVErrCode skRet = OH_AVDemuxer_SeekToTime(demuxer_, targetMs, SEEK_MODE_PREVIOUS_SYNC);
        if (skRet != AV_ERR_OK) {
            OH_AVDemuxer_SeekToTime(demuxer_, targetMs, SEEK_MODE_CLOSEST_SYNC);
        }
        OH_AudioCodec_Flush(decoder_);
        OH_AudioCodec_Start(decoder_);

        stretcher_.Reset();
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            ring_.Clear();
        }
        pendingStretched_.clear();
        pendingStretchedOffsetFrames_ = 0;
        fadeInCursor_ = 0;
        fadeInActive_ = true;
        demuxEos_ = false;
        decoderEos_ = false;
        flushedStretcher_ = false;
        skipBeforeUs_ = targetMs > 20 ? std::max<int64_t>(0, (targetMs - 15) * 1000LL) : -1;
        skippedPreSeekFrames_ = 0;
        lastDecodedPtsUs_ = targetMs * 1000LL;
        lastKnownMediaMs_ = targetMs;
        lastResyncMonoMs_ = MonotonicNowMs();

        OH_LOG_Print(
            LOG_APP,
            LOG_INFO,
            kLogDomain,
            kLogTag,
            "Seek sid=%{public}d targetMs=%{public}lld",
            sessionId_,
            static_cast<long long>(targetMs)
        );
    }

    void PushPendingStretchedToRing() {
        if (pendingStretched_.empty()) {
            return;
        }
        const int32_t ch = std::max(1, outChannels_);
        const int32_t totalFrames = static_cast<int32_t>(pendingStretched_.size() / static_cast<size_t>(ch));
        const int32_t remFrames = totalFrames - pendingStretchedOffsetFrames_;
        if (remFrames <= 0) {
            pendingStretched_.clear();
            pendingStretchedOffsetFrames_ = 0;
            return;
        }

        int32_t written = 0;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            written = ring_.Write(
                pendingStretched_.data() + static_cast<size_t>(pendingStretchedOffsetFrames_) * static_cast<size_t>(ch),
                remFrames,
                pendingStretchedEndMediaUs_,
                effectiveTempo_
            );
        }
        pendingStretchedOffsetFrames_ += written;
        if (pendingStretchedOffsetFrames_ >= totalFrames) {
            pendingStretched_.clear();
            pendingStretchedOffsetFrames_ = 0;
        }
    }

    bool DrainDecoderOutputs(std::string& outErr) {
        std::vector<int16_t> pcmTmp;
        while (!stopRequested_.load(std::memory_order_acquire)) {
            uint32_t outIdx = 0;
            OH_AVErrCode qRet = OH_AudioCodec_QueryOutputBuffer(decoder_, &outIdx, 0);
            if (qRet == AV_ERR_TRY_AGAIN_LATER) {
                return true;
            }
            if (qRet == AV_ERR_STREAM_CHANGED) {
                RefreshDecoderOutputFormat();
                continue;
            }
            if (qRet != AV_ERR_OK) {
                outErr = "dec_query_out_failed:" + std::to_string(qRet);
                return false;
            }

            OH_AVBuffer* outBuf = OH_AudioCodec_GetOutputBuffer(decoder_, outIdx);
            OH_AVCodecBufferAttr attr {};
            if (outBuf != nullptr && OH_AVBuffer_GetBufferAttr(outBuf, &attr) == AV_ERR_OK) {
                if ((attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
                    OH_AudioCodec_FreeOutputBuffer(decoder_, outIdx);
                    decoderEos_ = true;
                    return true;
                }
                if (attr.size > 0) {
                    if (!EnsureOutputPipelineReady(outErr)) {
                        OH_AudioCodec_FreeOutputBuffer(decoder_, outIdx);
                        return false;
                    }
                    uint8_t* ptr = OH_AVBuffer_GetAddr(outBuf);
                    if (ptr != nullptr) {
                        pcmTmp.clear();
                        AppendDecodedPcmAsS16(
                            ptr + attr.offset,
                            attr.size,
                            decSampleFormat_,
                            decChannels_,
                            outChannels_,
                            decimateFactor_,
                            pcmTmp
                        );
                        const int32_t frames = static_cast<int32_t>(pcmTmp.size() / static_cast<size_t>(outChannels_));
                        if (frames > 0) {
                            const int64_t frameDurUs = (static_cast<int64_t>(frames) * 1000000LL) / std::max(1, outSampleRate_);
                            int64_t framePtsUs = attr.pts;
                            if (framePtsUs < 0) {
                                framePtsUs = lastDecodedPtsUs_;
                            }
                            lastDecodedPtsUs_ = framePtsUs + frameDurUs;

                            // Trim pre-seek audio frames so post-seek playback begins at exact targetMs
                            if (skipBeforeUs_ >= 0) {
                                if ((framePtsUs + frameDurUs) < skipBeforeUs_ &&
                                    skippedPreSeekFrames_ < kMaxSkipAheadFramesLimit) {
                                    skippedPreSeekFrames_ += frames;
                                    OH_AudioCodec_FreeOutputBuffer(decoder_, outIdx);
                                    continue;
                                }
                                skipBeforeUs_ = -1;
                            }

                            stretcher_.SetTempo(effectiveTempo_);
                            stretcher_.PushInput(pcmTmp.data(), frames, framePtsUs);
                            int64_t endMediaUs = lastDecodedPtsUs_;
                            const int32_t outFrames = stretcher_.Process(pendingStretched_, &endMediaUs);
                            if (outFrames > 0) {
                                pendingStretchedEndMediaUs_ = endMediaUs;
                                PushPendingStretchedToRing();
                            }
                        }
                    }
                }
            }
            OH_AudioCodec_FreeOutputBuffer(decoder_, outIdx);
        }
        return true;
    }

    bool PumpOneDemuxFrame(std::string& outErr) {
        if (demuxEos_) {
            return true;
        }
        uint32_t inIdx = 0;
        OH_AVErrCode qRet = OH_AudioCodec_QueryInputBuffer(decoder_, &inIdx, kCodecQueryTimeoutUs);
        if (qRet == AV_ERR_TRY_AGAIN_LATER) {
            codecTimeoutCount_++;
            if (codecTimeoutCount_ > kMaxCodecTimeouts) {
                outErr = "dec_input_timeout";
                return false;
            }
            return true;
        }
        if (qRet != AV_ERR_OK) {
            outErr = "dec_query_in_failed:" + std::to_string(qRet);
            return false;
        }
        codecTimeoutCount_ = 0;

        OH_AVBuffer* inBuf = OH_AudioCodec_GetInputBuffer(decoder_, inIdx);
        if (inBuf == nullptr) {
            outErr = "dec_get_in_buf_null";
            return false;
        }

        OH_AVErrCode readRet = OH_AVDemuxer_ReadSampleBuffer(
            demuxer_, static_cast<uint32_t>(audioTrackIdx_), inBuf
        );
        if (readRet != AV_ERR_OK) {
            OH_AVCodecBufferAttr eosAttr {};
            eosAttr.offset = 0;
            eosAttr.size = 0;
            eosAttr.pts = lastDecodedPtsUs_;
            eosAttr.flags = AVCODEC_BUFFER_FLAGS_EOS;
            OH_AVBuffer_SetBufferAttr(inBuf, &eosAttr);
            OH_AudioCodec_PushInputBuffer(decoder_, inIdx);
            demuxEos_ = true;
            return true;
        }

        OH_AVCodecBufferAttr sampleAttr {};
        if (OH_AVBuffer_GetBufferAttr(inBuf, &sampleAttr) == AV_ERR_OK &&
            (sampleAttr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
            demuxEos_ = true;
        }

        OH_AVErrCode pushRet = OH_AudioCodec_PushInputBuffer(decoder_, inIdx);
        if (pushRet != AV_ERR_OK) {
            outErr = "dec_push_in_failed:" + std::to_string(pushRet);
            return false;
        }
        return true;
    }

    void UpdateClockSyncAndRenderer() {
        double targetSpeed = 1.0;
        bool desiredPlaying = false;
        bool interrupted = false;
        bool volDirty = false;
        float vol = 1.0f;
        bool hasMaster = false;
        int64_t masterPosMs = 0;
        int64_t masterWallMs = 0;
        bool masterPlaying = false;

        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            targetSpeed = targetSpeed_;
            desiredPlaying = desiredPlaying_;
            interrupted = interruptedBySystem_;
            volDirty = volumeDirty_;
            volumeDirty_ = false;
            vol = volume_;
            hasMaster = hasMasterSync_;
            masterPosMs = lastMasterPosMs_;
            masterWallMs = lastMasterWallMs_;
            masterPlaying = masterPlaying_;
        }

        if (volDirty && renderer_ != nullptr) {
            OH_AudioRenderer_SetVolume(renderer_, vol);
        }

        int64_t headMediaUs = -1;
        int32_t bufferedFrames = 0;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            bufferedFrames = ring_.AvailableFrames();
            if (!ring_.EstimateHeadMediaUs(outSampleRate_, rendererLatencyMs_, headMediaUs)) {
                headMediaUs = -1;
            }
        }

        const bool hasHeadMedia = (headMediaUs >= 0);
        if (hasHeadMedia) {
            lastKnownMediaMs_ = headMediaUs / 1000LL;
        }
        const int64_t headMediaMs = lastKnownMediaMs_;
        int64_t driftMs = 0;
        const int64_t nowMs = MonotonicNowMs();

        if (hasMaster && outputPipelineReady_ && hasHeadMedia) {
            const double elapsedMs = masterPlaying
                ? std::min(450.0, static_cast<double>(std::max<int64_t>(0, nowMs - masterWallMs)))
                : 0.0;
            const double predictedMasterMs = static_cast<double>(masterPosMs) + elapsedMs * targetSpeed;
            const double rawMediaDrift = predictedMasterMs - static_cast<double>(headMediaMs);
            const double safeSpeed = std::max(0.5, targetSpeed);
            const double wallDriftMs = rawMediaDrift / safeSpeed;
            driftMs = static_cast<int64_t>(std::llround(wallDriftMs));

            // Instant zero-seek initial alignment before starting renderer: drop extra pre-roll frames if slightly behind
            if (!rendererRunning_ && desiredPlaying && !interrupted && wallDriftMs > 40.0 && wallDriftMs <= 300.0 &&
                bufferedFrames > 0) {
                const int32_t dropOutFrames = static_cast<int32_t>(
                    (wallDriftMs * static_cast<double>(outSampleRate_)) / 1000.0
                );
                const int32_t minKeepFrames = std::max(256, (outSampleRate_ * 40) / 1000);
                if (dropOutFrames > 0 && (bufferedFrames - dropOutFrames) >= minKeepFrames) {
                    std::lock_guard<std::mutex> lock(ringMutex_);
                    ring_.DropFront(dropOutFrames);
                    bufferedFrames = ring_.AvailableFrames();
                }
            }

            if (std::fabs(wallDriftMs) <= kSyncWallDeadbandMs) {
                effectiveTempo_ = targetSpeed;
            } else if (std::fabs(wallDriftMs) <= kSyncWallHardResyncMs) {
                const double corr = std::max(-kSyncMaxCorrection, std::min(kSyncMaxCorrection, wallDriftMs / 1800.0));
                effectiveTempo_ = std::max(0.45, std::min(3.25, targetSpeed * (1.0 + corr)));
            } else if (desiredPlaying && (nowMs - lastResyncMonoMs_) >= kResyncCooldownMs) {
                // Large wall-clock drift (e.g. after network stall or loop wrap): hard resync demuxer with turnaround lead
                const double leadMediaMs = 95.0 * safeSpeed;
                const int64_t resyncTarget = std::max<int64_t>(0, static_cast<int64_t>(std::llround(predictedMasterMs + leadMediaMs)));
                PerformSeekLocked(resyncTarget);
                effectiveTempo_ = targetSpeed;
                return;
            } else {
                effectiveTempo_ = targetSpeed;
            }
        } else {
            effectiveTempo_ = targetSpeed;
        }

        const bool wantRun = desiredPlaying && !interrupted && !stopRequested_.load(std::memory_order_acquire);
        if (renderer_ != nullptr) {
            if (wantRun && !rendererRunning_) {
                const int32_t minStartFrames = (outSampleRate_ * 45) / 1000;
                if (bufferedFrames >= minStartFrames || decoderEos_) {
                    fadeInCursor_ = 0;
                    fadeInActive_ = true;
                    rendererShouldPlay_.store(true, std::memory_order_release);
                    OH_AudioStream_Result stRet = OH_AudioRenderer_Start(renderer_);
                    if (stRet == AUDIOSTREAM_SUCCESS) {
                        rendererRunning_ = true;
                    } else {
                        OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
                            "OH_AudioRenderer_Start failed sid=%{public}d ret=%{public}d",
                            sessionId_, static_cast<int32_t>(stRet));
                        rendererErrored_.store(true, std::memory_order_release);
                    }
                }
            } else if (!wantRun && rendererRunning_) {
                rendererShouldPlay_.store(false, std::memory_order_release);
                OH_AudioRenderer_Pause(renderer_);
                rendererRunning_ = false;
            }
        }

        const bool isEnded = decoderEos_ && flushedStretcher_ && bufferedFrames == 0 && pendingStretched_.empty();
        PitchAudioState st = PITCH_STATE_READY;
        if (isEnded) {
            st = PITCH_STATE_ENDED;
        } else if (rendererRunning_) {
            st = PITCH_STATE_PLAYING;
        } else if (readyFlag_) {
            st = desiredPlaying ? PITCH_STATE_READY : PITCH_STATE_PAUSED;
        } else {
            st = PITCH_STATE_OPENING;
        }
        UpdateStatus(st, readyFlag_, true, headMediaMs, driftMs);
    }

    void CleanupResources() {
        mutedForStop_.store(true, std::memory_order_release);
        rendererShouldPlay_.store(false, std::memory_order_release);

        if (renderer_ != nullptr) {
            if (rendererRunning_) {
                OH_AudioRenderer_Stop(renderer_);
                rendererRunning_ = false;
            }
            OH_AudioRenderer_Release(renderer_);
            renderer_ = nullptr;
        }
        if (decoder_ != nullptr) {
            OH_AudioCodec_Stop(decoder_);
            OH_AudioCodec_Destroy(decoder_);
            decoder_ = nullptr;
        }
        if (demuxer_ != nullptr) {
            OH_AVDemuxer_Destroy(demuxer_);
            demuxer_ = nullptr;
        }
        if (source_ != nullptr) {
            OH_AVSource_Destroy(source_);
            source_ = nullptr;
        }
        if (srcFd_ >= 0) {
            close(srcFd_);
            srcFd_ = -1;
        }
    }

    void WorkerLoop() {
        lastKnownMediaMs_ = initialStartPosMs_;
        UpdateStatus(PITCH_STATE_OPENING, false, true, initialStartPosMs_, 0);

        std::string errMsg;
        if (!OpenSourceAndDecoder(errMsg)) {
            if (!stopRequested_.load(std::memory_order_acquire)) {
                OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
                    "Open failed sid=%{public}d err=%{public}s", sessionId_, errMsg.c_str());
                UpdateStatus(PITCH_STATE_ERROR, false, false, initialStartPosMs_, 0, errMsg);
            }
            CleanupResources();
            return;
        }

        while (!stopRequested_.load(std::memory_order_acquire)) {
            if (rendererErrored_.load(std::memory_order_acquire)) {
                UpdateStatus(PITCH_STATE_ERROR, false, false, -1, 0, "renderer_error");
                break;
            }

            // 1. Handle explicit seek requests immediately
            int64_t seekTarget = -1;
            {
                std::lock_guard<std::mutex> lock(ctrlMutex_);
                if (pendingSeekMs_ >= 0) {
                    seekTarget = pendingSeekMs_;
                    pendingSeekMs_ = -1;
                }
            }
            if (seekTarget >= 0) {
                PerformSeekLocked(seekTarget);
            }

            // 2. Push any overflow stretched samples into ring buffer
            if (!pendingStretched_.empty()) {
                PushPendingStretchedToRing();
            }

            // 3. Determine whether to decode more PCM
            int32_t bufferedFrames = 0;
            {
                std::lock_guard<std::mutex> lock(ringMutex_);
                bufferedFrames = ring_.AvailableFrames();
            }

            const int32_t highWaterFrames = outputPipelineReady_
                ? (outSampleRate_ * kDecodeHighWaterMs) / 1000
                : 16384;
            const int32_t prerollFrames = outputPipelineReady_
                ? (outSampleRate_ * kPrerollTargetMs) / 1000
                : 6144;

            if (!readyFlag_ && outputPipelineReady_ && (bufferedFrames >= prerollFrames || decoderEos_)) {
                readyFlag_ = true;
                OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
                    "Preroll complete sid=%{public}d bufferedFrames=%{public}d eos=%{public}d",
                    sessionId_, bufferedFrames, decoderEos_ ? 1 : 0);
            }

            bool didWork = false;
            if (!decoderEos_ && pendingStretched_.empty() && bufferedFrames < highWaterFrames) {
                if (!demuxEos_) {
                    if (!PumpOneDemuxFrame(errMsg)) {
                        OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
                            "Demux/decode push error sid=%{public}d err=%{public}s", sessionId_, errMsg.c_str());
                        UpdateStatus(PITCH_STATE_ERROR, false, false, -1, 0, errMsg);
                        break;
                    }
                    didWork = true;
                }
                if (!DrainDecoderOutputs(errMsg)) {
                    OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
                        "Decode drain error sid=%{public}d err=%{public}s", sessionId_, errMsg.c_str());
                    UpdateStatus(PITCH_STATE_ERROR, false, false, -1, 0, errMsg);
                    break;
                }
                didWork = true;
            } else if (decoderEos_ && !flushedStretcher_ && outputPipelineReady_) {
                int64_t endMediaUs = lastDecodedPtsUs_;
                const int32_t tailFrames = stretcher_.Flush(pendingStretched_, &endMediaUs);
                if (tailFrames > 0) {
                    pendingStretchedEndMediaUs_ = endMediaUs;
                    PushPendingStretchedToRing();
                }
                flushedStretcher_ = true;
                if (!readyFlag_) {
                    readyFlag_ = true;
                }
            }

            // 4. Synchronize clock & renderer play/pause state
            if (readyFlag_) {
                UpdateClockSyncAndRenderer();
            }

            if (!didWork) {
                std::unique_lock<std::mutex> waitLock(waitMutex_);
                cv_.wait_for(waitLock, std::chrono::milliseconds(8));
            }
        }

        CleanupResources();
        OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag, "Worker stopped cleanly sid=%{public}d", sessionId_);
    }

    int32_t sessionId_ = 0;
    std::string uri_;
    int64_t initialStartPosMs_ = 0;

    // Media resources (owned & touched exclusively by WorkerLoop)
    int srcFd_ = -1;
    OH_AVSource* source_ = nullptr;
    OH_AVDemuxer* demuxer_ = nullptr;
    OH_AVCodec* decoder_ = nullptr;
    OH_AudioRenderer* renderer_ = nullptr;

    int32_t audioTrackIdx_ = -1;
    int64_t sourceDurationUs_ = 0;
    int32_t decSampleRate_ = 44100;
    int32_t decChannels_ = 2;
    int32_t decSampleFormat_ = SAMPLE_S16LE;
    int32_t outSampleRate_ = 48000;
    int32_t outChannels_ = 2;
    int32_t decimateFactor_ = 1;
    double rendererLatencyMs_ = 45.0;

    bool outputPipelineReady_ = false;
    bool readyFlag_ = false;
    bool rendererRunning_ = false;
    bool demuxEos_ = false;
    bool decoderEos_ = false;
    bool flushedStretcher_ = false;
    int32_t codecTimeoutCount_ = 0;
    int64_t skipBeforeUs_ = -1;
    int64_t skippedPreSeekFrames_ = 0;
    int64_t lastDecodedPtsUs_ = 0;
    int64_t lastKnownMediaMs_ = 0;
    int64_t lastResyncMonoMs_ = 0;

    WsolaStretcher stretcher_;
    double effectiveTempo_ = 1.0;
    std::vector<int16_t> pendingStretched_;
    int32_t pendingStretchedOffsetFrames_ = 0;
    int64_t pendingStretchedEndMediaUs_ = 0;

    // Audio callback fade-in state (touched on callback + reset while paused)
    int32_t fadeInTotalFrames_ = 288;
    int32_t fadeInCursor_ = 0;
    bool fadeInActive_ = true;

    std::mutex ringMutex_;
    PcmRingBuffer ring_;

    std::mutex ctrlMutex_;
    double targetSpeed_ = 1.0;
    float volume_ = 1.0f;
    bool volumeDirty_ = false;
    int32_t usageMode_ = 0;
    bool desiredPlaying_ = false;
    bool interruptedBySystem_ = false;
    int64_t pendingSeekMs_ = -1;
    bool hasMasterSync_ = false;
    int64_t lastMasterPosMs_ = 0;
    int64_t lastMasterWallMs_ = 0;
    bool masterPlaying_ = false;

    std::atomic<bool> stopRequested_{false};
    std::atomic<bool> mutedForStop_{false};
    std::atomic<bool> rendererShouldPlay_{false};
    std::atomic<bool> rendererErrored_{false};

    std::mutex statusMutex_;
    PitchAudioStatus status_;

    std::mutex waitMutex_;
    std::condition_variable cv_;
};

} // namespace

class PitchAudioSession {
public:
    explicit PitchAudioSession(int32_t id) : id_(id) {}

    ~PitchAudioSession() {
        Stop();
    }

    bool OpenUri(
        const std::string& uri,
        int64_t startPosMs,
        double speed,
        float volume,
        int32_t usageMode
    ) {
        std::shared_ptr<StreamRun> oldRun;
        std::shared_ptr<StreamRun> newRun = std::make_shared<StreamRun>(
            id_, uri, startPosMs, speed, volume, usageMode
        );
        {
            std::lock_guard<std::mutex> lock(mutex_);
            oldRun = activeRun_;
            activeRun_ = newRun;
        }
        if (oldRun != nullptr) {
            oldRun->RequestStop();
        }
        newRun->Start();
        return true;
    }

    void SetPlaying(bool playing) {
        std::shared_ptr<StreamRun> run = CurrentRun();
        if (run != nullptr) {
            run->SetPlaying(playing);
        }
    }

    void SetSpeed(double speed) {
        std::shared_ptr<StreamRun> run = CurrentRun();
        if (run != nullptr) {
            run->SetSpeed(speed);
        }
    }

    void SetVolume(float volume) {
        std::shared_ptr<StreamRun> run = CurrentRun();
        if (run != nullptr) {
            run->SetVolume(volume);
        }
    }

    void Seek(int64_t targetMs) {
        std::shared_ptr<StreamRun> run = CurrentRun();
        if (run != nullptr) {
            run->Seek(targetMs);
        }
    }

    void SyncMasterTime(int64_t masterPosMs, bool masterPlaying) {
        std::shared_ptr<StreamRun> run = CurrentRun();
        if (run != nullptr) {
            run->SyncMasterTime(masterPosMs, masterPlaying);
        }
    }

    PitchAudioStatus GetStatus() {
        std::shared_ptr<StreamRun> run = CurrentRun();
        if (run == nullptr) {
            return PitchAudioStatus();
        }
        return run->GetStatus();
    }

    void Stop() {
        std::shared_ptr<StreamRun> oldRun;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            oldRun = activeRun_;
            activeRun_.reset();
        }
        if (oldRun != nullptr) {
            oldRun->RequestStop();
        }
    }

private:
    std::shared_ptr<StreamRun> CurrentRun() {
        std::lock_guard<std::mutex> lock(mutex_);
        return activeRun_;
    }

    int32_t id_ = 0;
    std::mutex mutex_;
    std::shared_ptr<StreamRun> activeRun_;
};

PitchAudioSessionManager& PitchAudioSessionManager::Instance() {
    static PitchAudioSessionManager mgr;
    return mgr;
}

std::shared_ptr<PitchAudioSession> PitchAudioSessionManager::FindSession(int32_t sessionId) {
    std::lock_guard<std::mutex> lock(mutex_);
    auto it = sessions_.find(sessionId);
    if (it == sessions_.end()) {
        return nullptr;
    }
    return it->second;
}

int32_t PitchAudioSessionManager::CreateSession() {
    std::lock_guard<std::mutex> lock(mutex_);
    const int32_t sid = nextSessionId_++;
    sessions_[sid] = std::make_shared<PitchAudioSession>(sid);
    return sid;
}

bool PitchAudioSessionManager::OpenUri(
    int32_t sessionId,
    const std::string& uri,
    int64_t startPosMs,
    double speed,
    float volume,
    int32_t usageMode
) {
    auto sess = FindSession(sessionId);
    if (sess == nullptr) {
        return false;
    }
    return sess->OpenUri(uri, startPosMs, speed, volume, usageMode);
}

void PitchAudioSessionManager::SetPlaying(int32_t sessionId, bool playing) {
    auto sess = FindSession(sessionId);
    if (sess != nullptr) {
        sess->SetPlaying(playing);
    }
}

void PitchAudioSessionManager::SetSpeed(int32_t sessionId, double speed) {
    auto sess = FindSession(sessionId);
    if (sess != nullptr) {
        sess->SetSpeed(speed);
    }
}

void PitchAudioSessionManager::SetVolume(int32_t sessionId, float volume) {
    auto sess = FindSession(sessionId);
    if (sess != nullptr) {
        sess->SetVolume(volume);
    }
}

void PitchAudioSessionManager::Seek(int32_t sessionId, int64_t targetMs) {
    auto sess = FindSession(sessionId);
    if (sess != nullptr) {
        sess->Seek(targetMs);
    }
}

void PitchAudioSessionManager::SyncMasterTime(int32_t sessionId, int64_t masterPosMs, bool masterPlaying) {
    auto sess = FindSession(sessionId);
    if (sess != nullptr) {
        sess->SyncMasterTime(masterPosMs, masterPlaying);
    }
}

PitchAudioStatus PitchAudioSessionManager::GetStatus(int32_t sessionId) {
    auto sess = FindSession(sessionId);
    if (sess == nullptr) {
        PitchAudioStatus st;
        st.state = PITCH_STATE_IDLE;
        st.ready = false;
        st.healthy = false;
        st.error = "invalid_session";
        return st;
    }
    return sess->GetStatus();
}

void PitchAudioSessionManager::StopSession(int32_t sessionId) {
    auto sess = FindSession(sessionId);
    if (sess != nullptr) {
        sess->Stop();
    }
}

void PitchAudioSessionManager::DestroySession(int32_t sessionId) {
    std::shared_ptr<PitchAudioSession> sess;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        auto it = sessions_.find(sessionId);
        if (it != sessions_.end()) {
            sess = it->second;
            sessions_.erase(it);
        }
    }
    if (sess != nullptr) {
        sess->Stop();
    }
}

} // namespace balabala_pitch
