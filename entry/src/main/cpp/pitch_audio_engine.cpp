#include "pitch_audio_engine.h"
#include "wsola_stretcher.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <ctime>
#include <deque>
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

constexpr unsigned int kLogDomain = 0x0000;
constexpr const char* kLogTag = "BalaPitchAudio";

constexpr int64_t kCodecQueryTimeoutUs = 15000;     // 15 ms per input poll
constexpr int64_t kCodecOutputQueryTimeoutUs = 4000; // 4 ms bounded output wait (eliminates wait:0 us busy-spin/log flood)
constexpr int32_t kMaxCodecTimeouts = 120;          // ~1.8 s watchdog during active decode
constexpr int32_t kRingCapacityMs = 1500;           // 1.5 s ring buffer capacity
constexpr int32_t kMinStartMarginMs = 24;           // extra margin above 2 initial OHAudio startup callbacks
constexpr int32_t kMinStartFloorMs = 120;           // floor preroll before starting renderer
constexpr int32_t kHighWaterExtraMs = 96;           // headroom above minStartFrames to prevent callback underruns
constexpr int32_t kHighWaterFloorMs = 240;          // floor high-water decode throttle
constexpr int32_t kRawHistoryMaxMs = 1800;          // ~1.8 s rolling decoded raw PCM for instant RAM speed re-stretch
constexpr int32_t kSpeedKeepCushionMs = 24;         // keep 24 ms front cushion on speed switch before re-stretched audio
constexpr int32_t kHandoffFadeInMs = 10;            // 10 ms raised-cosine fade-in after pause/underrun
constexpr float kPrestartSilentVolume = 0.0001f;    // -80 dB: inaudible while keeping HpaeGainNode hot with real PCM
constexpr int32_t kUnderrunFadeOutMs = 3;           // 3 ms soft ramp on partial callback underrun
constexpr double kInitialSeekLeadWallMs = 220.0;    // startup lead for seek + decode + OHAudio spin-up
constexpr double kSyncWallDeadbandMs = 35.0;        // <= 35 ms wall-clock A/V offset: zero adjustment
constexpr double kSyncWallHardResyncMs = 350.0;     // > 350 ms wall-clock offset: resync (in-RAM splice first, hard seek fallback)
constexpr double kSyncWallCatastrophicMs = 900.0;   // > 900 ms offset: allowed even during speed-switch settle window
constexpr int64_t kSpeedSwitchSettleMs = 650;       // suppress normal hard resync for 650 ms after speed switch/handoff
constexpr int64_t kSpeedReleaseConvergeMs = 1400;   // wider pitch-invariant convergence window right after speed release
constexpr double kSyncMaxCorrection = 0.05;         // +/- 5% gentle pitch-invariant tempo nudge
constexpr double kSyncSettleMaxCorrection = 0.08;   // +/- 8% smooth convergence during post-speed-release settle window
constexpr double kInRamCatchupMaxWallMs = 1500.0;   // max positive lag handled by zero-pause in-RAM WSOLA splice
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

struct RingTimelineSegment {
    int32_t frames = 0;
    double startMediaUs = 0.0;
    double tempo = 1.0;
};

class PcmRingBuffer {
public:
    void Configure(int32_t capacityFrames, int32_t channels, int32_t sampleRate = 48000) {
        channels_ = (channels == 1) ? 1 : 2;
        sampleRate_ = std::max(8000, sampleRate > 0 ? sampleRate : 48000);
        capacityFrames_ = std::max(1024, capacityFrames);
        data_.assign(static_cast<size_t>(capacityFrames_) * static_cast<size_t>(channels_), 0);
        Clear();
    }

    void Clear() {
        readPos_ = 0;
        writePos_ = 0;
        sizeFrames_ = 0;
        segments_.clear();
        tailMediaUs_ = 0;
        tailTempo_ = 1.0;
        hasTailPts_ = false;
        lastReadMediaUs_ = 0.0;
        lastReadTempo_ = 1.0;
        hasLastReadPts_ = false;
    }

    int32_t AvailableFrames() const { return sizeFrames_; }
    int32_t FreeFrames() const { return capacityFrames_ - sizeFrames_; }
    int32_t Channels() const { return channels_; }
    int64_t TotalFramesRead() const { return totalFramesRead_; }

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

        const double safeTempo = std::max(0.45, std::min(3.25, std::isfinite(tempo) && tempo > 0.0 ? tempo : 1.0));
        const double usPerOutFrame = 1000000.0 / static_cast<double>(std::max(8000, sampleRate_));
        double segStartUs = 0.0;
        bool hasSegPts = false;
        if (endMediaUs >= 0) {
            const double fullBatchMediaUs = static_cast<double>(frames) * usPerOutFrame * safeTempo;
            segStartUs = std::max(0.0, static_cast<double>(endMediaUs) - fullBatchMediaUs);
            hasSegPts = true;
        } else if (!segments_.empty()) {
            const RingTimelineSegment& back = segments_.back();
            segStartUs = back.startMediaUs + static_cast<double>(back.frames) * usPerOutFrame * back.tempo;
            hasSegPts = true;
        } else if (hasLastReadPts_) {
            segStartUs = lastReadMediaUs_;
            hasSegPts = true;
        }

        if (hasSegPts) {
            RingTimelineSegment seg;
            seg.frames = toWrite;
            seg.startMediaUs = segStartUs;
            seg.tempo = safeTempo;
            segments_.push_back(seg);
            const double writtenEndUs = segStartUs + static_cast<double>(toWrite) * usPerOutFrame * safeTempo;
            tailMediaUs_ = static_cast<int64_t>(std::llround(writtenEndUs));
            tailTempo_ = safeTempo;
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
        totalFramesRead_ += toRead;
        ConsumeSegmentsFront(toRead);
        return toRead;
    }

    int32_t DropFront(int32_t frames) {
        if (frames <= 0 || sizeFrames_ <= 0) {
            return 0;
        }
        const int32_t toDrop = std::min(frames, sizeFrames_);
        readPos_ = (readPos_ + toDrop) % capacityFrames_;
        sizeFrames_ -= toDrop;
        totalFramesRead_ += toDrop;
        ConsumeSegmentsFront(toDrop);
        return toDrop;
    }

    bool PeekAndInspectAt(
        int32_t offsetFrames,
        int32_t countFrames,
        std::vector<int16_t>& outSamples,
        int64_t& outMediaUs
    ) const {
        if (offsetFrames < 0 || countFrames <= 0 || offsetFrames + countFrames > sizeFrames_ || capacityFrames_ <= 0) {
            return false;
        }
        const double usPerOutFrame = 1000000.0 / static_cast<double>(std::max(8000, sampleRate_));
        int32_t rem = offsetFrames;
        bool foundPts = false;
        for (const auto& seg : segments_) {
            if (rem < seg.frames) {
                const double pts = seg.startMediaUs + static_cast<double>(rem) * usPerOutFrame * seg.tempo;
                outMediaUs = pts > 0.0 ? static_cast<int64_t>(std::llround(pts)) : 0;
                foundPts = true;
                break;
            }
            rem -= seg.frames;
        }
        if (!foundPts) {
            if (!hasTailPts_) {
                return false;
            }
            outMediaUs = tailMediaUs_;
        }

        outSamples.resize(static_cast<size_t>(countFrames) * static_cast<size_t>(channels_));
        const int32_t startPos = (readPos_ + offsetFrames) % capacityFrames_;
        const int32_t firstPart = std::min(countFrames, capacityFrames_ - startPos);
        const int32_t secondPart = countFrames - firstPart;
        std::memcpy(
            outSamples.data(),
            data_.data() + static_cast<size_t>(startPos) * static_cast<size_t>(channels_),
            static_cast<size_t>(firstPart) * static_cast<size_t>(channels_) * sizeof(int16_t)
        );
        if (secondPart > 0) {
            std::memcpy(
                outSamples.data() + static_cast<size_t>(firstPart) * static_cast<size_t>(channels_),
                data_.data(),
                static_cast<size_t>(secondPart) * static_cast<size_t>(channels_) * sizeof(int16_t)
            );
        }
        return true;
    }

    void TruncateToFront(int32_t keepFrames) {
        if (capacityFrames_ <= 0) {
            return;
        }
        const int32_t clamped = std::max(0, std::min(keepFrames, sizeFrames_));
        sizeFrames_ = clamped;
        writePos_ = (readPos_ + clamped) % capacityFrames_;

        const double usPerOutFrame = 1000000.0 / static_cast<double>(std::max(8000, sampleRate_));
        int32_t remaining = clamped;
        auto it = segments_.begin();
        while (it != segments_.end() && remaining > 0) {
            if (it->frames <= remaining) {
                remaining -= it->frames;
                ++it;
            } else {
                it->frames = remaining;
                remaining = 0;
                ++it;
                break;
            }
        }
        if (it != segments_.end()) {
            segments_.erase(it, segments_.end());
        }
        if (!segments_.empty()) {
            const RingTimelineSegment& back = segments_.back();
            const double endUs = back.startMediaUs + static_cast<double>(back.frames) * usPerOutFrame * back.tempo;
            tailMediaUs_ = static_cast<int64_t>(std::llround(endUs));
            tailTempo_ = back.tempo;
            hasTailPts_ = true;
        } else if (hasLastReadPts_) {
            tailMediaUs_ = static_cast<int64_t>(std::llround(lastReadMediaUs_));
            tailTempo_ = lastReadTempo_;
            hasTailPts_ = true;
        }
    }

    bool EstimateHeadMediaUs(int32_t sampleRate, double hwLatencyMs, int64_t& outMediaUs) const {
        if (sampleRate <= 0) {
            return false;
        }
        const double latencyUs = std::max(0.0, hwLatencyMs) * 1000.0;
        if (!segments_.empty()) {
            const RingTimelineSegment& front = segments_.front();
            const double hwTempo = hasLastReadPts_ ? lastReadTempo_ : front.tempo;
            const double estUs = front.startMediaUs - latencyUs * hwTempo;
            outMediaUs = estUs > 0.0 ? static_cast<int64_t>(std::llround(estUs)) : 0;
            return true;
        }
        if (hasLastReadPts_) {
            const double estUs = lastReadMediaUs_ - latencyUs * lastReadTempo_;
            outMediaUs = estUs > 0.0 ? static_cast<int64_t>(std::llround(estUs)) : 0;
            return true;
        }
        if (!hasTailPts_) {
            return false;
        }
        const double bufferedOutUs = (static_cast<double>(sizeFrames_) * 1000000.0) / static_cast<double>(sampleRate);
        const double estUs = static_cast<double>(tailMediaUs_) - (bufferedOutUs + latencyUs) * tailTempo_;
        outMediaUs = estUs > 0.0 ? static_cast<int64_t>(std::llround(estUs)) : 0;
        return true;
    }

private:
    void ConsumeSegmentsFront(int32_t count) {
        const double usPerOutFrame = 1000000.0 / static_cast<double>(std::max(8000, sampleRate_));
        int32_t rem = count;
        while (rem > 0 && !segments_.empty()) {
            RingTimelineSegment& front = segments_.front();
            if (front.frames <= rem) {
                rem -= front.frames;
                lastReadMediaUs_ = front.startMediaUs + static_cast<double>(front.frames) * usPerOutFrame * front.tempo;
                lastReadTempo_ = front.tempo;
                hasLastReadPts_ = true;
                segments_.pop_front();
            } else {
                const double advUs = static_cast<double>(rem) * usPerOutFrame * front.tempo;
                front.startMediaUs += advUs;
                front.frames -= rem;
                lastReadMediaUs_ = front.startMediaUs;
                lastReadTempo_ = front.tempo;
                hasLastReadPts_ = true;
                rem = 0;
            }
        }
    }

    int32_t channels_ = 2;
    int32_t sampleRate_ = 48000;
    int32_t capacityFrames_ = 0;
    int32_t readPos_ = 0;
    int32_t writePos_ = 0;
    int32_t sizeFrames_ = 0;
    int64_t totalFramesRead_ = 0;
    int64_t tailMediaUs_ = 0;
    double tailTempo_ = 1.0;
    bool hasTailPts_ = false;
    double lastReadMediaUs_ = 0.0;
    double lastReadTempo_ = 1.0;
    bool hasLastReadPts_ = false;
    std::deque<RingTimelineSegment> segments_;
    std::vector<int16_t> data_;
};

class RawPcmHistory {
public:
    void Configure(int32_t sampleRate, int32_t channels, int32_t maxMs) {
        sampleRate_ = std::max(8000, sampleRate > 0 ? sampleRate : 48000);
        channels_ = (channels == 1) ? 1 : 2;
        maxFrames_ = std::max(4096, (sampleRate_ * std::max(300, maxMs)) / 1000);
        Clear();
    }

    void Clear() {
        samples_.clear();
        headPtsUs_ = 0.0;
        hasPts_ = false;
    }

    int32_t BufferedFrames() const {
        if (channels_ <= 0) {
            return 0;
        }
        return static_cast<int32_t>(samples_.size() / static_cast<size_t>(channels_));
    }

    void Append(const int16_t* pcm, int32_t frames, int64_t firstFramePtsUs) {
        if (pcm == nullptr || frames <= 0 || channels_ <= 0 || sampleRate_ <= 0) {
            return;
        }
        const int32_t existing = BufferedFrames();
        if (firstFramePtsUs >= 0) {
            const double existingUs = (static_cast<double>(existing) * 1000000.0) / static_cast<double>(sampleRate_);
            if (!hasPts_) {
                headPtsUs_ = std::max(0.0, static_cast<double>(firstFramePtsUs) - existingUs);
                hasPts_ = true;
            } else {
                const double predictedUs = headPtsUs_ + existingUs;
                if (std::fabs(static_cast<double>(firstFramePtsUs) - predictedUs) > 40000.0) {
                    headPtsUs_ = std::max(0.0, static_cast<double>(firstFramePtsUs) - existingUs);
                }
            }
        }
        const size_t sampleCount = static_cast<size_t>(frames) * static_cast<size_t>(channels_);
        samples_.insert(samples_.end(), pcm, pcm + sampleCount);

        const int32_t total = BufferedFrames();
        if (total > maxFrames_) {
            const int32_t drop = total - maxFrames_;
            const size_t dropSamples = static_cast<size_t>(drop) * static_cast<size_t>(channels_);
            samples_.erase(samples_.begin(), samples_.begin() + static_cast<std::ptrdiff_t>(dropSamples));
            if (hasPts_) {
                headPtsUs_ += (static_cast<double>(drop) * 1000000.0) / static_cast<double>(sampleRate_);
            }
        }
    }

    bool ExtractFromMediaUs(
        int64_t targetMediaUs,
        int32_t preContextFrames,
        std::vector<int16_t>& outPcm,
        int64_t& outStartPtsUs,
        double& outNominalOffset
    ) const {
        if (!hasPts_ || sampleRate_ <= 0 || channels_ <= 0) {
            return false;
        }
        const int32_t total = BufferedFrames();
        if (total <= 0) {
            return false;
        }
        const double relFrames = ((static_cast<double>(targetMediaUs) - headPtsUs_) * static_cast<double>(sampleRate_)) / 1000000.0;
        if (relFrames < -1024.0 || relFrames >= static_cast<double>(total)) {
            return false;
        }
        const double clampedTarget = std::max(0.0, std::min(static_cast<double>(total - 1), relFrames));
        const int32_t startFrame = std::max(0, static_cast<int32_t>(std::floor(clampedTarget)) - std::max(0, preContextFrames));
        const int32_t copyFrames = total - startFrame;
        if (copyFrames <= 0) {
            return false;
        }
        const size_t startSample = static_cast<size_t>(startFrame) * static_cast<size_t>(channels_);
        outPcm.assign(samples_.begin() + static_cast<std::ptrdiff_t>(startSample), samples_.end());
        const double startPts = headPtsUs_ + (static_cast<double>(startFrame) * 1000000.0) / static_cast<double>(sampleRate_);
        outStartPtsUs = startPts > 0.0 ? static_cast<int64_t>(std::llround(startPts)) : 0;
        outNominalOffset = clampedTarget - static_cast<double>(startFrame);
        return true;
    }

private:
    int32_t sampleRate_ = 48000;
    int32_t channels_ = 2;
    int32_t maxFrames_ = 86400;
    double headPtsUs_ = 0.0;
    bool hasPts_ = false;
    std::vector<int16_t> samples_;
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
        handoffActive_.store(false, std::memory_order_release);
        stopRequested_.store(true, std::memory_order_release);
        cv_.notify_all();
    }

    void SetPlaying(bool playing) {
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            desiredPlaying_ = playing;
            if (playing) {
                interruptedBySystem_ = false;
                masterPlaying_ = true;
                volumeDirty_ = true;
            } else {
                masterPlaying_ = false;
            }
        }
        if (playing) {
            handoffActive_.store(true, std::memory_order_release);
            rendererShouldPlay_.store(true, std::memory_order_release);
        } else {
            rendererShouldPlay_.store(false, std::memory_order_release);
        }
        cv_.notify_all();
    }

    void SetSpeed(double speed) {
        const int64_t nowMs = MonotonicNowMs();
        const double clean = ClampSpeed(speed);
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            if (std::fabs(clean - targetSpeed_) > 1.0e-4) {
                // Piecewise-integrate master position at OLD speed up to nowMs before switching targetSpeed_
                if (hasMasterSync_ && masterPlaying_) {
                    const double dt = std::min(450.0, static_cast<double>(std::max<int64_t>(0, nowMs - lastMasterWallMs_)));
                    lastMasterPosMs_ += static_cast<int64_t>(std::llround(dt * targetSpeed_));
                    lastMasterWallMs_ = nowMs;
                }
                targetSpeed_ = clean;
                speedChangeGen_++;
            }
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
        if (self == nullptr) {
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

        const bool mutedStop = mutedForStop_.load(std::memory_order_acquire);
        const bool shouldPlay = rendererShouldPlay_.load(std::memory_order_acquire);
        if (mutedStop || !shouldPlay) {
            std::memset(dst, 0, static_cast<size_t>(byteLen));
            // Smooth 2 ms decay from last output sample to zero so pause/stop never clicks
            if (lastSampleL_ != 0 || lastSampleR_ != 0) {
                const int32_t decayFrames = std::min(reqFrames, std::max(32, (outSampleRate_ * 2) / 1000));
                for (int32_t f = 0; f < decayFrames; ++f) {
                    const float w = 1.0f - (static_cast<float>(f + 1) / static_cast<float>(decayFrames));
                    if (ch == 2) {
                        const size_t idx = static_cast<size_t>(f) * 2U;
                        dst[idx] = static_cast<int16_t>(std::lrintf(static_cast<float>(lastSampleL_) * w));
                        dst[idx + 1U] = static_cast<int16_t>(std::lrintf(static_cast<float>(lastSampleR_) * w));
                    } else {
                        dst[f] = static_cast<int16_t>(std::lrintf(static_cast<float>(lastSampleL_) * w));
                    }
                }
                lastSampleL_ = 0;
                lastSampleR_ = 0;
            }
            handoffGain_ = 0.0f;
            return;
        }

        int32_t gotFrames = 0;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            gotFrames = ring_.Read(dst, reqFrames);
        }

        if (gotFrames < reqFrames) {
            // Apply soft 3 ms fade-out on partial underrun tail to prevent audible click/pop
            if (gotFrames > 0) {
                const int32_t tailRamp = std::min(gotFrames, std::max(32, (outSampleRate_ * kUnderrunFadeOutMs) / 1000));
                const int32_t tailStart = gotFrames - tailRamp;
                for (int32_t i = 0; i < tailRamp; ++i) {
                    const float w = 1.0f - (static_cast<float>(i + 1) / static_cast<float>(tailRamp));
                    const int32_t f = tailStart + i;
                    if (ch == 2) {
                        const size_t idx = static_cast<size_t>(f) * 2U;
                        dst[idx] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[idx]) * w));
                        dst[idx + 1U] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[idx + 1U]) * w));
                    } else {
                        dst[f] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[f]) * w));
                    }
                }
            }
            const size_t zeroOffset = static_cast<size_t>(gotFrames) * static_cast<size_t>(ch);
            const size_t zeroCount = static_cast<size_t>(reqFrames - gotFrames) * static_cast<size_t>(ch);
            std::memset(dst + zeroOffset, 0, zeroCount * sizeof(int16_t));
            handoffGain_ = 0.0f;
            lastSampleL_ = 0;
            lastSampleR_ = 0;
        }

        if (gotFrames > 0 && handoffGain_ < 0.999f) {
            const float step = 1.0f / static_cast<float>(std::max(64, fadeInTotalFrames_));
            for (int32_t f = 0; f < gotFrames && handoffGain_ < 1.0f; ++f) {
                handoffGain_ = std::min(1.0f, handoffGain_ + step);
                const float gain = 0.5f * (1.0f - std::cos(3.14159265f * handoffGain_));
                if (ch == 2) {
                    const size_t idx = static_cast<size_t>(f) * 2U;
                    dst[idx] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[idx]) * gain));
                    dst[idx + 1U] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[idx + 1U]) * gain));
                } else {
                    dst[f] = static_cast<int16_t>(std::lrintf(static_cast<float>(dst[f]) * gain));
                }
            }
        }

        if (gotFrames == reqFrames && gotFrames > 0) {
            if (ch == 2) {
                const size_t lastIdx = static_cast<size_t>(gotFrames - 1) * 2U;
                lastSampleL_ = dst[lastIdx];
                lastSampleR_ = dst[lastIdx + 1U];
            } else {
                lastSampleL_ = dst[gotFrames - 1];
                lastSampleR_ = lastSampleL_;
            }
        }

        callbackTicksWhileRunning_.fetch_add(1, std::memory_order_release);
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

        int64_t initialSeekMs = initialStartPosMs_;
        {
            const int64_t nowMs = MonotonicNowMs();
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            if (hasMasterSync_) {
                double target = static_cast<double>(lastMasterPosMs_);
                if (masterPlaying_) {
                    const double elapsed = std::min(450.0, static_cast<double>(std::max<int64_t>(0, nowMs - lastMasterWallMs_)));
                    target += (elapsed + kInitialSeekLeadWallMs) * std::max(0.5, targetSpeed_);
                }
                initialSeekMs = std::max<int64_t>(0, static_cast<int64_t>(std::llround(target)));
            }
        }
        if (sourceDurationUs_ > 600000) {
            const int64_t maxSafeMs = std::max<int64_t>(0, (sourceDurationUs_ / 1000LL) - 500);
            if (initialSeekMs > maxSafeMs) {
                initialSeekMs = maxSafeMs;
            }
        }
        lastKnownMediaMs_ = initialSeekMs;
        lastDecodedPtsUs_ = initialSeekMs * 1000LL;

        if (initialSeekMs > 20) {
            OH_AVErrCode skRet = OH_AVDemuxer_SeekToTime(demuxer_, initialSeekMs, SEEK_MODE_PREVIOUS_SYNC);
            if (skRet != AV_ERR_OK) {
                OH_AVDemuxer_SeekToTime(demuxer_, initialSeekMs, SEEK_MODE_CLOSEST_SYNC);
            }
            skipBeforeUs_ = std::max<int64_t>(0, (initialSeekMs - 15) * 1000LL);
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
        fadeInTotalFrames_ = std::max(64, (outSampleRate_ * kHandoffFadeInMs) / 1000);
        handoffGain_ = 0.0f;
        lastSampleL_ = 0;
        lastSampleR_ = 0;

        stretcher_.Configure(outSampleRate_, outChannels_);
        rawHistory_.Configure(outSampleRate_, outChannels_, kRawHistoryMaxMs);
        double initSpeed = 1.0;
        float initVol = 1.0f;
        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            initSpeed = targetSpeed_;
            initVol = volume_;
            volumeDirty_ = false;
            handledSpeedGen_ = speedChangeGen_;
        }
        effectiveTempo_ = initSpeed;
        stretcher_.SetTempo(effectiveTempo_);

        const int32_t ringCapFrames = (outSampleRate_ * kRingCapacityMs) / 1000;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            ring_.Configure(ringCapFrames, outChannels_, outSampleRate_);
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

        // Start renderer at -80 dB so HpaeGainNode stays hot with real aligned PCM before handoff ramp
        rendererAudibleVolumeApplied_ = false;
        OH_AudioRenderer_SetVolume(renderer_, kPrestartSilentVolume);

        // Query real callback block size (API 10); OH_AudioRenderer_Start bursts 2 initial callbacks to prefill
        // its client buffer, so startup preroll must exceed 2 * callbackFrames_ + margin to avoid any silent frames.
        int32_t cbFrames = 0;
        if (OH_AudioRenderer_GetFrameSizeInCallback(renderer_, &cbFrames) == AUDIOSTREAM_SUCCESS &&
            cbFrames >= 240 && cbFrames <= (outSampleRate_ / 4)) {
            callbackFrames_ = cbFrames;
        } else {
            callbackFrames_ = std::max(240, (outSampleRate_ * 40) / 1000);
        }
        const int32_t minStartFloor = (outSampleRate_ * kMinStartFloorMs) / 1000;
        const int32_t minStartMargin = (outSampleRate_ * kMinStartMarginMs) / 1000;
        minStartFrames_ = std::max(minStartFloor, callbackFrames_ * 2 + minStartMargin);

        const int32_t highWaterFloor = (outSampleRate_ * kHighWaterFloorMs) / 1000;
        const int32_t highWaterExtra = (outSampleRate_ * kHighWaterExtraMs) / 1000;
        highWaterFrames_ = std::min(
            std::max(minStartFrames_ + 1024, (ringCapFrames * 3) / 4),
            std::max(highWaterFloor, minStartFrames_ + highWaterExtra)
        );

        const double cbMs = (static_cast<double>(callbackFrames_) * 1000.0) / static_cast<double>(std::max(8000, outSampleRate_));
        rendererLatencyMs_ = std::max(45.0, std::min(140.0, cbMs * 0.75 + 25.0));

        // Explicitly NEVER call OH_AudioRenderer_SetSpeed so HarmonyOS AudioSpeed/libsonic is completely bypassed.
        OH_LOG_Print(
            LOG_APP,
            LOG_INFO,
            kLogDomain,
            kLogTag,
            "WSOLA renderer ready sid=%{public}d sr=%{public}d ch=%{public}d speed=%.2f usage=%{public}d cbF=%{public}d minF=%{public}d hiF=%{public}d latMs=%.0f nativeRate=1.0x",
            sessionId_,
            outSampleRate_,
            outChannels_,
            initSpeed,
            usageMode_,
            callbackFrames_,
            minStartFrames_,
            highWaterFrames_,
            rendererLatencyMs_
        );

        outputPipelineReady_ = true;
        return true;
    }

    void MeasureRendererLatencyMs(int64_t nowMs) {
        if (renderer_ == nullptr || !rendererRunning_ || outSampleRate_ <= 0) {
            return;
        }
        if ((nowMs - lastLatencyProbeMonoMs_) < 250) {
            return;
        }
        lastLatencyProbeMonoMs_ = nowMs;
        int64_t framesWritten = 0;
        int64_t framePos = 0;
        int64_t tsNs = 0;
        if (OH_AudioRenderer_GetFramesWritten(renderer_, &framesWritten) != AUDIOSTREAM_SUCCESS ||
            OH_AudioRenderer_GetTimestamp(renderer_, CLOCK_MONOTONIC, &framePos, &tsNs) != AUDIOSTREAM_SUCCESS) {
            return;
        }
        if (framesWritten <= 0 || framePos <= 0 || tsNs <= 0) {
            return;
        }
        struct timespec nowTs {};
        if (clock_gettime(CLOCK_MONOTONIC, &nowTs) != 0) {
            return;
        }
        const int64_t nowNs = static_cast<int64_t>(nowTs.tv_sec) * 1000000000LL + static_cast<int64_t>(nowTs.tv_nsec);
        const double dtSec = std::max(0.0, std::min(0.25, static_cast<double>(nowNs - tsNs) / 1000000000.0));
        const double estPlayedNow = static_cast<double>(framePos) + dtSec * static_cast<double>(outSampleRate_);
        const double queuedFrames = static_cast<double>(framesWritten) - estPlayedNow;
        if (queuedFrames > 0.0 && queuedFrames < static_cast<double>(outSampleRate_) * 0.35) {
            const double measuredMs = std::max(20.0, std::min(180.0, (queuedFrames * 1000.0) / static_cast<double>(outSampleRate_)));
            rendererLatencyMs_ = rendererLatencyMs_ * 0.75 + measuredMs * 0.25;
        }
    }

    bool RestretchRingInPlace(double newSpeed, int64_t overrideTargetMediaUs = -1) {
        if (!outputPipelineReady_ || outSampleRate_ <= 0) {
            return false;
        }
        const int32_t ch = std::max(1, outChannels_);
        const int32_t ovFrames = stretcher_.OverlapFrames();
        const int32_t keepFrames = std::max(256, (outSampleRate_ * kSpeedKeepCushionMs) / 1000);
        const int32_t minExcessFrames = overrideTargetMediaUs >= 0 ? 0 : ((outSampleRate_ * 20) / 1000);

        int64_t snapRead = 0;
        int64_t cutMediaUs = 0;
        std::vector<int16_t> tailPcm;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            const int32_t avail = ring_.AvailableFrames();
            if (avail <= keepFrames + ovFrames + minExcessFrames) {
                return false;
            }
            snapRead = ring_.TotalFramesRead();
            if (!ring_.PeekAndInspectAt(keepFrames, ovFrames, tailPcm, cutMediaUs)) {
                return false;
            }
        }

        int64_t extractTargetUs = overrideTargetMediaUs >= 0 ? overrideTargetMediaUs : cutMediaUs;
        // When dropping speed back to <= 1.05x, align forward inside RAM history if audio lagged behind AVPlayer
        if (overrideTargetMediaUs < 0 && newSpeed <= 1.05) {
            bool hasMaster = false;
            int64_t masterPosMs = 0;
            int64_t masterWallMs = 0;
            bool masterPlaying = false;
            {
                std::lock_guard<std::mutex> lock(ctrlMutex_);
                hasMaster = hasMasterSync_;
                masterPosMs = lastMasterPosMs_;
                masterWallMs = lastMasterWallMs_;
                masterPlaying = masterPlaying_;
            }
            if (hasMaster && masterPlaying) {
                const int64_t nowMs = MonotonicNowMs();
                const double elapsedMs = std::min(450.0, static_cast<double>(std::max<int64_t>(0, nowMs - masterWallMs)));
                const double predictedMasterMs = static_cast<double>(masterPosMs) + elapsedMs * std::max(0.5, newSpeed);
                const int64_t alignedUs = static_cast<int64_t>(
                    std::llround((predictedMasterMs + static_cast<double>(kSpeedKeepCushionMs) * std::max(0.5, newSpeed)) * 1000.0)
                );
                const int64_t forwardLagUs = alignedUs - cutMediaUs;
                if (forwardLagUs >= 80000LL && forwardLagUs <= 800000LL) {
                    extractTargetUs = alignedUs;
                }
            }
        }

        std::vector<int16_t> rawSlice;
        int64_t rawStartPtsUs = 0;
        double nominalOffset = 0.0;
        if (!rawHistory_.ExtractFromMediaUs(
                extractTargetUs,
                stretcher_.SeekRadiusFrames() + 128,
                rawSlice,
                rawStartPtsUs,
                nominalOffset)) {
            if (overrideTargetMediaUs >= 0) {
                return false;
            }
            extractTargetUs = cutMediaUs;
            if (!rawHistory_.ExtractFromMediaUs(
                    extractTargetUs,
                    stretcher_.SeekRadiusFrames() + 128,
                    rawSlice,
                    rawStartPtsUs,
                    nominalOffset)) {
                return false;
            }
        }
        const int32_t rawFrames = static_cast<int32_t>(rawSlice.size() / static_cast<size_t>(ch));
        if (rawFrames < ovFrames * 2) {
            return false;
        }

        pendingStretched_.clear();
        pendingStretchedOffsetFrames_ = 0;
        stretcher_.PrimeFromOverlapTail(tailPcm.data(), ovFrames, nominalOffset);
        stretcher_.SetTempo(newSpeed);
        stretcher_.PushInput(rawSlice.data(), rawFrames, rawStartPtsUs);

        std::vector<int16_t> freshStretched;
        int64_t freshEndMediaUs = extractTargetUs;
        const int32_t freshFrames = stretcher_.Process(freshStretched, &freshEndMediaUs);
        if (freshFrames <= 0) {
            return false;
        }

        int32_t written = 0;
        int32_t startOffset = 0;
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            const int64_t consumed = ring_.TotalFramesRead() - snapRead;
            if (consumed <= static_cast<int64_t>(keepFrames)) {
                ring_.TruncateToFront(keepFrames - static_cast<int32_t>(consumed));
            } else {
                ring_.TruncateToFront(0);
                startOffset = std::min(freshFrames, static_cast<int32_t>(consumed - static_cast<int64_t>(keepFrames)));
            }
            const int32_t remFresh = freshFrames - startOffset;
            if (remFresh > 0) {
                written = ring_.Write(
                    freshStretched.data() + static_cast<size_t>(startOffset) * static_cast<size_t>(ch),
                    remFresh,
                    freshEndMediaUs,
                    newSpeed
                );
            }
        }

        const int32_t consumedFresh = startOffset + written;
        if (consumedFresh < freshFrames) {
            pendingStretched_.assign(
                freshStretched.begin() + static_cast<std::ptrdiff_t>(static_cast<size_t>(consumedFresh) * static_cast<size_t>(ch)),
                freshStretched.end()
            );
            pendingStretchedOffsetFrames_ = 0;
            pendingStretchedEndMediaUs_ = freshEndMediaUs;
        }

        OH_LOG_Print(
            LOG_APP,
            LOG_INFO,
            kLogDomain,
            kLogTag,
            "Instant speed restretch sid=%{public}d speed=%.2f keptMs=%{public}d freshFrames=%{public}d splice=%{public}d",
            sessionId_,
            newSpeed,
            kSpeedKeepCushionMs,
            freshFrames,
            (extractTargetUs != cutMediaUs) ? 1 : 0
        );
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
        rawHistory_.Clear();
        {
            std::lock_guard<std::mutex> lock(ringMutex_);
            ring_.Clear();
        }
        pendingStretched_.clear();
        pendingStretchedOffsetFrames_ = 0;
        callbackTicksWhileRunning_.store(0, std::memory_order_release);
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

    bool DrainDecoderOutputs(std::string& outErr, bool forceDrain, bool& outDrained) {
        outDrained = false;
        const int32_t maxDrain = (demuxEos_ || forceDrain) ? 4 : 1;
        int32_t drainedCount = 0;
        while (!stopRequested_.load(std::memory_order_acquire) && drainedCount < maxDrain) {
            uint32_t outIdx = 0;
            OH_AVErrCode qRet = OH_AudioCodec_QueryOutputBuffer(decoder_, &outIdx, kCodecOutputQueryTimeoutUs);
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

            drainedCount++;
            outDrained = true;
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
                        pcmTmp_.clear();
                        AppendDecodedPcmAsS16(
                            ptr + attr.offset,
                            attr.size,
                            decSampleFormat_,
                            decChannels_,
                            outChannels_,
                            decimateFactor_,
                            pcmTmp_
                        );
                        const int32_t frames = static_cast<int32_t>(pcmTmp_.size() / static_cast<size_t>(outChannels_));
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

                            rawHistory_.Append(pcmTmp_.data(), frames, framePtsUs);
                            stretcher_.SetTempo(effectiveTempo_);
                            stretcher_.PushInput(pcmTmp_.data(), frames, framePtsUs);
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

    bool PumpOneDemuxFrame(std::string& outErr, bool& outPushed, bool& outInputFull) {
        outPushed = false;
        outInputFull = false;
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
            outInputFull = true;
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
            outPushed = true;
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
        outPushed = true;
        return true;
    }

    void UpdateOpeningPrestart() {
        double targetSpeed = 1.0;
        bool desiredPlaying = false;
        bool interrupted = false;
        bool hasMaster = false;
        int64_t masterPosMs = 0;
        int64_t masterWallMs = 0;
        bool masterPlaying = false;

        {
            std::lock_guard<std::mutex> lock(ctrlMutex_);
            targetSpeed = targetSpeed_;
            desiredPlaying = desiredPlaying_;
            interrupted = interruptedBySystem_;
            hasMaster = hasMasterSync_;
            masterPosMs = lastMasterPosMs_;
            masterWallMs = lastMasterWallMs_;
            masterPlaying = masterPlaying_;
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
        if (headMediaUs >= 0) {
            lastKnownMediaMs_ = headMediaUs / 1000LL;
        }
        const int64_t headMediaMs = lastKnownMediaMs_;
        const int64_t nowMs = MonotonicNowMs();
        const double safeSpeed = std::max(0.5, targetSpeed);

        double predictedMasterMs = static_cast<double>(headMediaMs);
        double wallDriftMs = 0.0;
        if (hasMaster && headMediaUs >= 0) {
            const double elapsedMs = masterPlaying
                ? std::min(450.0, static_cast<double>(std::max<int64_t>(0, nowMs - masterWallMs)))
                : 0.0;
            predictedMasterMs = static_cast<double>(masterPosMs) + elapsedMs * targetSpeed;
            wallDriftMs = (predictedMasterMs - static_cast<double>(headMediaMs)) / safeSpeed;
        }
        const int64_t driftMs = static_cast<int64_t>(std::llround(wallDriftMs));

        const bool wantPrestart = (masterPlaying || desiredPlaying) &&
            !interrupted && !stopRequested_.load(std::memory_order_acquire);

        if (!wantPrestart) {
            if (rendererRunning_ && renderer_ != nullptr) {
                rendererShouldPlay_.store(false, std::memory_order_release);
                OH_AudioRenderer_Pause(renderer_);
                rendererRunning_ = false;
            }
            if (bufferedFrames >= minStartFrames_ || decoderEos_) {
                lastResyncMonoMs_ = nowMs;
                lastSpeedChangeMonoMs_ = nowMs;
                readyFlag_ = true;
                OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
                    "Preroll complete (paused) sid=%{public}d bufferedFrames=%{public}d eos=%{public}d",
                    sessionId_, bufferedFrames, decoderEos_ ? 1 : 0);
                UpdateStatus(PITCH_STATE_READY, true, true, headMediaMs, driftMs);
            } else {
                UpdateStatus(PITCH_STATE_OPENING, false, true, headMediaMs, driftMs);
            }
            return;
        }

        if (!rendererRunning_) {
            if (bufferedFrames < minStartFrames_ && !decoderEos_) {
                UpdateStatus(PITCH_STATE_OPENING, false, true, headMediaMs, driftMs);
                return;
            }
            if (hasMaster && headMediaUs >= 0 && !decoderEos_) {
                // If cold open took unusually long and fell behind master, re-seek ONCE while AVPlayer is still audible
                if (wallDriftMs > kSyncWallHardResyncMs && prestartResyncCount_ < 1) {
                    prestartResyncCount_++;
                    leadWaitStartMonoMs_ = 0;
                    const int64_t targetMs = std::max<int64_t>(
                        0, static_cast<int64_t>(std::llround(predictedMasterMs + kInitialSeekLeadWallMs * safeSpeed))
                    );
                    PerformSeekLocked(targetMs);
                    UpdateStatus(PITCH_STATE_OPENING, false, true, targetMs, 0);
                    return;
                }
                // If lead-compensated buffer is still > 120 ms ahead of master, wait briefly for master to approach
                if (wallDriftMs < -120.0) {
                    if (leadWaitStartMonoMs_ <= 0) {
                        leadWaitStartMonoMs_ = nowMs;
                    }
                    if ((nowMs - leadWaitStartMonoMs_) < 420) {
                        UpdateStatus(PITCH_STATE_OPENING, false, true, headMediaMs, driftMs);
                        return;
                    }
                }
                // Trim modest positive lag before starting renderer while keeping >= minStartFrames_
                if (wallDriftMs > 45.0 && bufferedFrames > minStartFrames_) {
                    const int32_t dropOutFrames = static_cast<int32_t>(
                        (wallDriftMs * static_cast<double>(outSampleRate_)) / 1000.0
                    );
                    const int32_t maxDrop = bufferedFrames - minStartFrames_;
                    const int32_t actualDrop = std::min(dropOutFrames, maxDrop);
                    if (actualDrop > 0) {
                        std::lock_guard<std::mutex> lock(ringMutex_);
                        ring_.DropFront(actualDrop);
                    }
                }
            }

            if (renderer_ != nullptr) {
                callbackTicksWhileRunning_.store(0, std::memory_order_release);
                preStartMonoMs_ = nowMs;
                rendererShouldPlay_.store(true, std::memory_order_release);
                OH_AudioStream_Result stRet = OH_AudioRenderer_Start(renderer_);
                if (stRet == AUDIOSTREAM_SUCCESS) {
                    rendererRunning_ = true;
                } else {
                    OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
                        "OH_AudioRenderer_Start prestart failed sid=%{public}d ret=%{public}d",
                        sessionId_, static_cast<int32_t>(stRet));
                    rendererErrored_.store(true, std::memory_order_release);
                }
            }
            UpdateStatus(PITCH_STATE_OPENING, false, true, headMediaMs, driftMs);
            return;
        }

        // Renderer is pre-started at -80 dB with real PCM; wait until AudioServer has actually started rendering
        // frames (framePos > 0) so zero-drain gap on HpaeGainNode handoff is 0 ms.
        MeasureRendererLatencyMs(nowMs);
        const int32_t ticks = callbackTicksWhileRunning_.load(std::memory_order_acquire);
        const int64_t preElapsed = preStartMonoMs_ > 0 ? std::max<int64_t>(0, nowMs - preStartMonoMs_) : 0;
        int64_t renderedFramePos = 0;
        int64_t renderedTsNs = 0;
        const bool hasRenderedPos = renderer_ != nullptr &&
            OH_AudioRenderer_GetTimestamp(renderer_, CLOCK_MONOTONIC, &renderedFramePos, &renderedTsNs) == AUDIOSTREAM_SUCCESS &&
            renderedFramePos > 0;
        const bool pipelineLive = (hasRenderedPos && ticks >= 1) || decoderEos_ || (ticks >= 2 && preElapsed >= 260) || preElapsed >= 360;
        if (!pipelineLive) {
            UpdateStatus(PITCH_STATE_OPENING, false, true, headMediaMs, driftMs);
            return;
        }

        // Final micro-trim right before promoting so handoff drift is near zero
        if (hasMaster && headMediaUs >= 0 && wallDriftMs > 45.0 && bufferedFrames > minStartFrames_) {
            const int32_t dropOutFrames = static_cast<int32_t>(
                (wallDriftMs * static_cast<double>(outSampleRate_)) / 1000.0
            );
            const int32_t maxDrop = bufferedFrames - minStartFrames_;
            const int32_t actualDrop = std::min(dropOutFrames, maxDrop);
            if (actualDrop > 0) {
                std::lock_guard<std::mutex> lock(ringMutex_);
                ring_.DropFront(actualDrop);
                bufferedFrames = ring_.AvailableFrames();
            }
        }

        lastResyncMonoMs_ = nowMs;
        lastSpeedChangeMonoMs_ = nowMs;
        readyFlag_ = true;
        OH_LOG_Print(
            LOG_APP,
            LOG_INFO,
            kLogDomain,
            kLogTag,
            "Preroll+prestart ready sid=%{public}d ticks=%{public}d preMs=%{public}lld driftMs=%{public}lld buffered=%{public}d latMs=%.0f",
            sessionId_,
            ticks,
            static_cast<long long>(preElapsed),
            static_cast<long long>(driftMs),
            bufferedFrames,
            rendererLatencyMs_
        );
        UpdateStatus(PITCH_STATE_READY, true, true, headMediaMs, driftMs);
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

        const bool isAudibleHandedOff = handoffActive_.load(std::memory_order_acquire);
        if (renderer_ != nullptr) {
            if (isAudibleHandedOff && !rendererAudibleVolumeApplied_) {
                rendererAudibleVolumeApplied_ = true;
                // Use immediate SetVolume IPC (~1 ms, matching AVPlayer.setVolume(0.0)) instead of SetVolumeWithRamp:
                // empirically verified on HarmonyOS AudioFramework that SetVolumeWithRamp only steps on client write
                // callbacks (~2*cbMs = 198 ms delay), whereas direct SetVolume lets HpaeGainNode cross-switch both
                // streams smoothly inside the exact same 20 ms mixer cycle with 0 ms silence gap.
                OH_AudioRenderer_SetVolume(renderer_, vol);
            } else if (volDirty && rendererAudibleVolumeApplied_) {
                OH_AudioRenderer_SetVolume(renderer_, vol);
            }
        }

        const int64_t nowMs = MonotonicNowMs();
        MeasureRendererLatencyMs(nowMs);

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

        if (hasMaster && outputPipelineReady_ && hasHeadMedia) {
            const double elapsedMs = masterPlaying
                ? std::min(450.0, static_cast<double>(std::max<int64_t>(0, nowMs - masterWallMs)))
                : 0.0;
            const double predictedMasterMs = static_cast<double>(masterPosMs) + elapsedMs * targetSpeed;
            const double rawMediaDrift = predictedMasterMs - static_cast<double>(headMediaMs);
            const double safeSpeed = std::max(0.5, targetSpeed);
            const double wallDriftMs = rawMediaDrift / safeSpeed;
            driftMs = static_cast<int64_t>(std::llround(wallDriftMs));

            // Instant zero-seek alignment before starting renderer after a pause/resume
            if (!rendererRunning_ && desiredPlaying && !interrupted && wallDriftMs > 40.0 && wallDriftMs <= 300.0 &&
                bufferedFrames > minStartFrames_) {
                const int32_t dropOutFrames = static_cast<int32_t>(
                    (wallDriftMs * static_cast<double>(outSampleRate_)) / 1000.0
                );
                const int32_t maxDrop = bufferedFrames - minStartFrames_;
                const int32_t actualDrop = std::min(dropOutFrames, maxDrop);
                if (actualDrop > 0) {
                    std::lock_guard<std::mutex> lock(ringMutex_);
                    ring_.DropFront(actualDrop);
                    bufferedFrames = ring_.AvailableFrames();
                }
            }

            const double absWallDrift = std::fabs(wallDriftMs);
            const int64_t sinceSpeedMs = lastSpeedChangeMonoMs_ > 0 ? std::max<int64_t>(0, nowMs - lastSpeedChangeMonoMs_) : kSpeedReleaseConvergeMs;
            const int64_t sinceResyncMs = lastResyncMonoMs_ > 0 ? std::max<int64_t>(0, nowMs - lastResyncMonoMs_) : kResyncCooldownMs;
            const int64_t settleWindowMs = (targetSpeed <= 1.05) ? kSpeedReleaseConvergeMs : kSpeedSwitchSettleMs;
            const bool allowHardResync = desiredPlaying &&
                isAudibleHandedOff &&
                absWallDrift > kSyncWallHardResyncMs &&
                sinceResyncMs >= kResyncCooldownMs &&
                (sinceSpeedMs >= settleWindowMs || absWallDrift > kSyncWallCatastrophicMs);

            if (absWallDrift <= kSyncWallDeadbandMs) {
                effectiveTempo_ = targetSpeed;
            } else if (allowHardResync) {
                // Prefer zero-pause in-RAM WSOLA splice when positive lag is already decoded in rawHistory_
                if (wallDriftMs > kSyncWallHardResyncMs && wallDriftMs <= kInRamCatchupMaxWallMs) {
                    const int64_t spliceUs = std::max<int64_t>(
                        0,
                        static_cast<int64_t>(std::llround((predictedMasterMs + static_cast<double>(kSpeedKeepCushionMs) * safeSpeed) * 1000.0))
                    );
                    if (RestretchRingInPlace(targetSpeed, spliceUs)) {
                        lastResyncMonoMs_ = nowMs;
                        effectiveTempo_ = targetSpeed;
                        return;
                    }
                }
                // Large wall-clock drift (e.g. after network stall or loop wrap): hard resync demuxer with turnaround lead
                const double leadMediaMs = 95.0 * safeSpeed;
                const int64_t resyncTarget = std::max<int64_t>(0, static_cast<int64_t>(std::llround(predictedMasterMs + leadMediaMs)));
                PerformSeekLocked(resyncTarget);
                effectiveTempo_ = targetSpeed;
                return;
            } else {
                // During post-release convergence from high speed -> 1.0x, if the restretched buffer has > 220 ms
                // positive lag and enough headroom in ring_/rawHistory_, splice forward smoothly inside RAM once.
                if (desiredPlaying && isAudibleHandedOff && targetSpeed <= 1.05 &&
                    sinceSpeedMs >= 220 && sinceSpeedMs < kSpeedReleaseConvergeMs &&
                    sinceResyncMs >= kResyncCooldownMs && wallDriftMs > 220.0 && wallDriftMs <= kInRamCatchupMaxWallMs) {
                    const int64_t spliceUs = std::max<int64_t>(
                        0,
                        static_cast<int64_t>(std::llround((predictedMasterMs + static_cast<double>(kSpeedKeepCushionMs) * safeSpeed) * 1000.0))
                    );
                    if (RestretchRingInPlace(targetSpeed, spliceUs)) {
                        lastResyncMonoMs_ = nowMs;
                        effectiveTempo_ = targetSpeed;
                        return;
                    }
                }
                const bool inConvergeWin = sinceSpeedMs < kSpeedReleaseConvergeMs;
                const double maxCorr = inConvergeWin ? kSyncSettleMaxCorrection : kSyncMaxCorrection;
                const double divisor = inConvergeWin ? 1200.0 : 1800.0;
                const double corr = std::max(-maxCorr, std::min(maxCorr, wallDriftMs / divisor));
                effectiveTempo_ = std::max(0.45, std::min(3.25, targetSpeed * (1.0 + corr)));
            }
        } else {
            effectiveTempo_ = targetSpeed;
        }

        // Before JS completes promotion (!isAudibleHandedOff), keep pre-started renderer spinning if master is playing
        const bool wantRun = (isAudibleHandedOff ? desiredPlaying : (desiredPlaying || masterPlaying)) &&
            !interrupted && !stopRequested_.load(std::memory_order_acquire);
        if (renderer_ != nullptr) {
            if (wantRun && !rendererRunning_) {
                if (bufferedFrames >= minStartFrames_ || decoderEos_) {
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
        } else if (rendererRunning_ && isAudibleHandedOff) {
            st = PITCH_STATE_PLAYING;
        } else if (readyFlag_) {
            st = desiredPlaying ? PITCH_STATE_READY : PITCH_STATE_PAUSED;
        } else {
            st = PITCH_STATE_OPENING;
        }
        UpdateStatus(st, readyFlag_, !rendererErrored_.load(std::memory_order_acquire), headMediaMs, driftMs);
    }

    void CleanupResources() {
        mutedForStop_.store(true, std::memory_order_release);
        handoffActive_.store(false, std::memory_order_release);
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
            int64_t observedSpeedGen = 0;
            double observedTargetSpeed = 1.0;
            {
                std::lock_guard<std::mutex> lock(ctrlMutex_);
                if (pendingSeekMs_ >= 0) {
                    seekTarget = pendingSeekMs_;
                    pendingSeekMs_ = -1;
                }
                observedSpeedGen = speedChangeGen_;
                observedTargetSpeed = targetSpeed_;
            }
            if (seekTarget >= 0) {
                PerformSeekLocked(seekTarget);
            }

            // 1.5 Handle instant RAM speed re-stretch whenever targetSpeed changes on a warm pipeline
            if (observedSpeedGen != handledSpeedGen_) {
                handledSpeedGen_ = observedSpeedGen;
                lastSpeedChangeMonoMs_ = MonotonicNowMs();
                effectiveTempo_ = observedTargetSpeed;
                if (outputPipelineReady_ && readyFlag_) {
                    RestretchRingInPlace(observedTargetSpeed);
                } else if (outputPipelineReady_) {
                    stretcher_.SetTempo(observedTargetSpeed);
                }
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

            const int32_t highWaterFrames = outputPipelineReady_ ? highWaterFrames_ : 16384;

            bool didWork = false;
            if (!decoderEos_ && pendingStretched_.empty() && bufferedFrames < highWaterFrames) {
                bool pushedAny = false;
                bool inputFull = false;
                if (!demuxEos_) {
                    if (!PumpOneDemuxFrame(errMsg, pushedAny, inputFull)) {
                        OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
                            "Demux/decode push error sid=%{public}d err=%{public}s", sessionId_, errMsg.c_str());
                        UpdateStatus(PITCH_STATE_ERROR, false, false, -1, 0, errMsg);
                        break;
                    }
                }
                bool drainedAny = false;
                if (pushedAny || inputFull || demuxEos_) {
                    if (!DrainDecoderOutputs(errMsg, inputFull, drainedAny)) {
                        OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag,
                            "Decode drain error sid=%{public}d err=%{public}s", sessionId_, errMsg.c_str());
                        UpdateStatus(PITCH_STATE_ERROR, false, false, -1, 0, errMsg);
                        break;
                    }
                }
                didWork = pushedAny || drainedAny;
            } else if (decoderEos_ && !flushedStretcher_ && outputPipelineReady_) {
                int64_t endMediaUs = lastDecodedPtsUs_;
                const int32_t tailFrames = stretcher_.Flush(pendingStretched_, &endMediaUs);
                if (tailFrames > 0) {
                    pendingStretchedEndMediaUs_ = endMediaUs;
                    PushPendingStretchedToRing();
                }
                flushedStretcher_ = true;
            }

            // 4. Advance silent pre-start priming or active clock sync & renderer state
            if (outputPipelineReady_) {
                if (!readyFlag_) {
                    UpdateOpeningPrestart();
                } else {
                    UpdateClockSyncAndRenderer();
                }
            }

            if (!didWork) {
                std::unique_lock<std::mutex> waitLock(waitMutex_);
                cv_.wait_for(waitLock, std::chrono::milliseconds(6));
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
    int32_t callbackFrames_ = 1920;
    int32_t minStartFrames_ = 5280;
    int32_t highWaterFrames_ = 10560;
    double rendererLatencyMs_ = 55.0;

    bool outputPipelineReady_ = false;
    bool readyFlag_ = false;
    bool rendererRunning_ = false;
    bool rendererAudibleVolumeApplied_ = false;
    bool demuxEos_ = false;
    bool decoderEos_ = false;
    bool flushedStretcher_ = false;
    int32_t codecTimeoutCount_ = 0;
    int32_t prestartResyncCount_ = 0;
    int64_t skipBeforeUs_ = -1;
    int64_t skippedPreSeekFrames_ = 0;
    int64_t lastDecodedPtsUs_ = 0;
    int64_t lastKnownMediaMs_ = 0;
    int64_t lastResyncMonoMs_ = 0;
    int64_t lastSpeedChangeMonoMs_ = 0;
    int64_t lastLatencyProbeMonoMs_ = 0;
    int64_t preStartMonoMs_ = 0;
    int64_t leadWaitStartMonoMs_ = 0;
    int64_t handledSpeedGen_ = 0;

    WsolaStretcher stretcher_;
    RawPcmHistory rawHistory_;
    double effectiveTempo_ = 1.0;
    std::vector<int16_t> pcmTmp_;
    std::vector<int16_t> pendingStretched_;
    int32_t pendingStretchedOffsetFrames_ = 0;
    int64_t pendingStretchedEndMediaUs_ = 0;

    // Audio callback ramp & de-click state (touched exclusively on OHAudio callback thread once started)
    int32_t fadeInTotalFrames_ = 864;
    float handoffGain_ = 0.0f;
    int16_t lastSampleL_ = 0;
    int16_t lastSampleR_ = 0;

    std::mutex ringMutex_;
    PcmRingBuffer ring_;

    std::mutex ctrlMutex_;
    double targetSpeed_ = 1.0;
    int64_t speedChangeGen_ = 0;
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
    std::atomic<bool> handoffActive_{false};
    std::atomic<bool> rendererShouldPlay_{false};
    std::atomic<bool> rendererErrored_{false};
    std::atomic<int32_t> callbackTicksWhileRunning_{0};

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
