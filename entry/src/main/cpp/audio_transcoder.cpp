#include "audio_transcoder.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <fcntl.h>
#include <sys/stat.h>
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
#include <multimedia/player_framework/native_avmuxer.h>
#include <multimedia/player_framework/native_avsource.h>

namespace balabala_audio {

namespace {

constexpr unsigned int kLogDomain = 0xD00B111;
constexpr const char* kLogTag = "BalaAudioTx";
constexpr int32_t kAacLcFrameSamples = 1024;
constexpr int64_t kSyncQueryTimeoutUs = 50000;   // 50ms per poll
constexpr int32_t kMaxConsecutiveTimeouts = 80;  // 4s watchdog

int32_t SampleRateToAdtsFreqIndex(int32_t sampleRate) {
    switch (sampleRate) {
        case 96000: return 0;
        case 88200: return 1;
        case 64000: return 2;
        case 48000: return 3;
        case 44100: return 4;
        case 32000: return 5;
        case 24000: return 6;
        case 22050: return 7;
        case 16000: return 8;
        case 12000: return 9;
        case 11025: return 10;
        case 8000:  return 11;
        case 7350:  return 12;
        default:    return 4; // 44100Hz fallback
    }
}

bool IsSupportedAacSampleRate(int32_t sr) {
    return sr == 8000 || sr == 11025 || sr == 12000 || sr == 16000 ||
           sr == 22050 || sr == 24000 || sr == 32000 || sr == 44100 || sr == 48000;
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
    std::vector<int16_t>& outFifo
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
        bytesPerSample = 2; // SAMPLE_S16LE default
    }

    const int32_t frameBytes = bytesPerSample * srcChannels;
    if (frameBytes <= 0) {
        return;
    }
    const int32_t totalFrames = sizeBytes / frameBytes;
    if (totalFrames <= 0) {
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

    const int32_t step = (decimateFactor >= 2) ? 2 : 1;
    outFifo.reserve(outFifo.size() + static_cast<size_t>((totalFrames / step) * dstChannels));

    auto emitFrame = [&](int32_t frameIdx, int16_t& outL, int16_t& outR) {
        if (srcChannels == 1) {
            outL = readSampleS16(frameIdx, 0);
            outR = outL;
        } else if (srcChannels == 2) {
            outL = readSampleS16(frameIdx, 0);
            outR = readSampleS16(frameIdx, 1);
        } else if (srcChannels >= 6) {
            // 5.1+ 标准声道顺序 (FL, FR, FC, LFE, BL, BR) 下混为立体声
            int32_t fl = readSampleS16(frameIdx, 0);
            int32_t fr = readSampleS16(frameIdx, 1);
            int32_t fc = readSampleS16(frameIdx, 2);
            int32_t bl = readSampleS16(frameIdx, 4);
            int32_t br = readSampleS16(frameIdx, 5);
            int32_t l = (fl * 100 + fc * 71 + bl * 71) / 170;
            int32_t r = (fr * 100 + fc * 71 + br * 71) / 170;
            outL = ClampS16(l);
            outR = ClampS16(r);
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

    if (step == 1 && sampleFormat == SAMPLE_S16LE && srcChannels == dstChannels &&
        (srcChannels == 1 || srcChannels == 2)) {
        const auto* s16 = reinterpret_cast<const int16_t*>(data);
        const size_t sampleCount = static_cast<size_t>(totalFrames) * static_cast<size_t>(srcChannels);
        outFifo.insert(outFifo.end(), s16, s16 + sampleCount);
        return;
    }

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
            outFifo.push_back(l0);
        } else {
            outFifo.push_back(l0);
            outFifo.push_back(r0);
        }
    }
}

struct TranscodeResources {
    int srcFd = -1;
    int dstFd = -1;
    OH_AVSource* source = nullptr;
    OH_AVDemuxer* demuxer = nullptr;
    OH_AVCodec* decoder = nullptr;
    OH_AVCodec* encoder = nullptr;
    OH_AVMuxer* muxer = nullptr;
    OH_AVBuffer* muxBuf = nullptr;
    bool muxerStarted = false;

    ~TranscodeResources() {
        if (muxBuf != nullptr) {
            OH_AVBuffer_Destroy(muxBuf);
            muxBuf = nullptr;
        }
        if (muxer != nullptr) {
            if (muxerStarted) {
                OH_AVMuxer_Stop(muxer);
                muxerStarted = false;
            }
            OH_AVMuxer_Destroy(muxer);
            muxer = nullptr;
        }
        if (encoder != nullptr) {
            OH_AudioCodec_Stop(encoder);
            OH_AudioCodec_Destroy(encoder);
            encoder = nullptr;
        }
        if (decoder != nullptr) {
            OH_AudioCodec_Stop(decoder);
            OH_AudioCodec_Destroy(decoder);
            decoder = nullptr;
        }
        if (demuxer != nullptr) {
            OH_AVDemuxer_Destroy(demuxer);
            demuxer = nullptr;
        }
        if (source != nullptr) {
            OH_AVSource_Destroy(source);
            source = nullptr;
        }
        if (dstFd >= 0) {
            close(dstFd);
            dstFd = -1;
        }
        if (srcFd >= 0) {
            close(srcFd);
            srcFd = -1;
        }
    }
};

} // namespace

AudioTranscodeResult TranscodeAudioToAacFile(
    const std::string& srcPath,
    const std::string& dstPath,
    int32_t targetBitrateBps,
    int64_t maxOutputBytes
) {
    AudioTranscodeResult res;
    if (srcPath.empty() || dstPath.empty()) {
        res.error = "empty_path";
        return res;
    }

    const int32_t clampedBitrate = std::max(24000, std::min(256000, targetBitrateBps > 0 ? targetBitrateBps : 64000));
    const int64_t muxByteBudget = maxOutputBytes > 0
        ? std::max<int64_t>(65536, maxOutputBytes - std::max<int64_t>(65536, maxOutputBytes / 50))
        : 0;

    auto cleanupFailedDst = [&]() {
        unlink(dstPath.c_str());
    };

    TranscodeResources r;
    r.srcFd = open(srcPath.c_str(), O_RDONLY);
    if (r.srcFd < 0) {
        res.error = "open_src_failed";
        return res;
    }
    struct stat srcSt {};
    if (fstat(r.srcFd, &srcSt) != 0 || srcSt.st_size < 16) {
        res.error = "src_stat_invalid";
        return res;
    }

    r.source = OH_AVSource_CreateWithFD(r.srcFd, 0, static_cast<int64_t>(srcSt.st_size));
    if (r.source == nullptr) {
        res.error = "create_source_failed";
        return res;
    }

    OH_AVFormat* srcFmt = OH_AVSource_GetSourceFormat(r.source);
    if (srcFmt == nullptr) {
        res.error = "get_source_format_failed";
        return res;
    }
    int32_t trackCount = 0;
    OH_AVFormat_GetIntValue(srcFmt, OH_MD_KEY_TRACK_COUNT, &trackCount);
    int64_t sourceDurationUs = 0;
    OH_AVFormat_GetLongValue(srcFmt, OH_MD_KEY_DURATION, &sourceDurationUs);
    OH_AVFormat_Destroy(srcFmt);

    int32_t audioTrackIdx = -1;
    std::string srcMime;
    int32_t srcSampleRate = 44100;
    int32_t srcChannels = 2;
    int64_t srcChannelLayout = CH_LAYOUT_STEREO;
    int64_t srcBitrate = 0;
    int32_t srcIsAdts = 0;
    bool hasSrcIsAdts = false;
    std::vector<uint8_t> srcCodecConfig;

    for (int32_t i = 0; i < trackCount; ++i) {
        OH_AVFormat* tf = OH_AVSource_GetTrackFormat(r.source, static_cast<uint32_t>(i));
        if (tf == nullptr) {
            continue;
        }
        int32_t trackType = -1;
        OH_AVFormat_GetIntValue(tf, OH_MD_KEY_TRACK_TYPE, &trackType);
        if (trackType == MEDIA_TYPE_AUD) {
            audioTrackIdx = i;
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

    if (audioTrackIdx < 0 || srcMime.empty()) {
        res.error = "no_audio_track";
        return res;
    }

    if (srcBitrate <= 0 && sourceDurationUs > 1000000) {
        srcBitrate = (static_cast<int64_t>(srcSt.st_size) * 8LL * 1000000LL) / sourceDurationUs;
    }
    res.sourceBitrateBps = srcBitrate;

    r.demuxer = OH_AVDemuxer_CreateWithSource(r.source);
    if (r.demuxer == nullptr) {
        res.error = "create_demuxer_failed";
        return res;
    }
    if (OH_AVDemuxer_SelectTrackByID(r.demuxer, static_cast<uint32_t>(audioTrackIdx)) != AV_ERR_OK) {
        res.error = "select_track_failed";
        return res;
    }

    r.decoder = OH_AudioCodec_CreateByMime(srcMime.c_str(), false);
    if (r.decoder == nullptr) {
        res.error = "create_decoder_failed:" + srcMime;
        return res;
    }

    OH_AVFormat* decFmt = OH_AVFormat_Create();
    if (decFmt == nullptr) {
        res.error = "alloc_dec_fmt_failed";
        return res;
    }
    OH_AVFormat_SetIntValue(decFmt, OH_MD_KEY_AUD_SAMPLE_RATE, srcSampleRate > 0 ? srcSampleRate : 44100);
    OH_AVFormat_SetIntValue(decFmt, OH_MD_KEY_AUD_CHANNEL_COUNT, srcChannels > 0 ? srcChannels : 2);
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

    OH_AVErrCode decCfgRet = OH_AudioCodec_Configure(r.decoder, decFmt);
    OH_AVFormat_Destroy(decFmt);
    if (decCfgRet != AV_ERR_OK) {
        res.error = "configure_decoder_failed:" + std::to_string(decCfgRet);
        return res;
    }
    if (OH_AudioCodec_Prepare(r.decoder) != AV_ERR_OK || OH_AudioCodec_Start(r.decoder) != AV_ERR_OK) {
        res.error = "start_decoder_failed";
        return res;
    }

    int32_t decSampleRate = srcSampleRate > 0 ? srcSampleRate : 44100;
    int32_t decChannels = srcChannels > 0 ? srcChannels : 2;
    int32_t decSampleFormat = SAMPLE_S16LE;

    int32_t encSampleRate = 44100;
    int32_t encChannels = 2;
    int32_t decimateFactor = 1;
    int32_t muxAudioTrackId = -1;
    bool encoderReady = false;

    int64_t encodedSampleFrames = 0;
    int64_t muxedFrameCount = 0;
    int64_t muxedPayloadBytes = 0;
    int64_t lastMuxPtsUs = -1;
    bool budgetHit = false;
    bool pipelineError = false;
    std::string pipelineErrMsg;

    std::vector<int16_t> pcmFifo;
    pcmFifo.reserve(kAacLcFrameSamples * 8);

    auto refreshDecoderFormat = [&]() {
        OH_AVFormat* outDesc = OH_AudioCodec_GetOutputDescription(r.decoder);
        if (outDesc == nullptr) {
            return;
        }
        int32_t sr = 0;
        int32_t ch = 0;
        int32_t sf = 0;
        if (OH_AVFormat_GetIntValue(outDesc, OH_MD_KEY_AUD_SAMPLE_RATE, &sr) && sr > 0) {
            decSampleRate = sr;
        }
        if (OH_AVFormat_GetIntValue(outDesc, OH_MD_KEY_AUD_CHANNEL_COUNT, &ch) && ch > 0) {
            decChannels = ch;
        }
        if (OH_AVFormat_GetIntValue(outDesc, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, &sf)) {
            decSampleFormat = sf;
        }
        OH_AVFormat_Destroy(outDesc);
    };

    auto ensureEncoderAndMuxer = [&]() -> bool {
        if (encoderReady) {
            return true;
        }
        refreshDecoderFormat();

        if (decSampleRate == 96000) {
            encSampleRate = 48000;
            decimateFactor = 2;
        } else if (decSampleRate == 88200) {
            encSampleRate = 44100;
            decimateFactor = 2;
        } else if (IsSupportedAacSampleRate(decSampleRate)) {
            encSampleRate = decSampleRate;
            decimateFactor = 1;
        } else {
            encSampleRate = 44100;
            decimateFactor = 1;
        }
        encChannels = (decChannels == 1) ? 1 : 2;
        const int64_t encChannelLayout = (encChannels == 1) ? CH_LAYOUT_MONO : CH_LAYOUT_STEREO;

        r.encoder = OH_AudioCodec_CreateByMime(OH_AVCODEC_MIMETYPE_AUDIO_AAC, true);
        if (r.encoder == nullptr) {
            pipelineError = true;
            pipelineErrMsg = "create_encoder_failed";
            return false;
        }

        OH_AVFormat* encFmt = OH_AVFormat_Create();
        if (encFmt == nullptr) {
            pipelineError = true;
            pipelineErrMsg = "alloc_enc_fmt_failed";
            return false;
        }
        OH_AVFormat_SetIntValue(encFmt, OH_MD_KEY_AUD_SAMPLE_RATE, encSampleRate);
        OH_AVFormat_SetIntValue(encFmt, OH_MD_KEY_AUD_CHANNEL_COUNT, encChannels);
        OH_AVFormat_SetLongValue(encFmt, OH_MD_KEY_CHANNEL_LAYOUT, encChannelLayout);
        OH_AVFormat_SetIntValue(encFmt, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, SAMPLE_S16LE);
        OH_AVFormat_SetLongValue(encFmt, OH_MD_KEY_BITRATE, static_cast<int64_t>(clampedBitrate));
        OH_AVFormat_SetIntValue(encFmt, OH_MD_KEY_PROFILE, AAC_PROFILE_LC);
        OH_AVFormat_SetIntValue(encFmt, OH_MD_KEY_ENABLE_SYNC_MODE, 1);

        OH_AVErrCode encCfgRet = OH_AudioCodec_Configure(r.encoder, encFmt);
        OH_AVFormat_Destroy(encFmt);
        if (encCfgRet != AV_ERR_OK) {
            pipelineError = true;
            pipelineErrMsg = "configure_encoder_failed:" + std::to_string(encCfgRet);
            return false;
        }
        if (OH_AudioCodec_Prepare(r.encoder) != AV_ERR_OK || OH_AudioCodec_Start(r.encoder) != AV_ERR_OK) {
            pipelineError = true;
            pipelineErrMsg = "start_encoder_failed";
            return false;
        }

        r.dstFd = open(dstPath.c_str(), O_CREAT | O_RDWR | O_TRUNC, 0644);
        if (r.dstFd < 0) {
            pipelineError = true;
            pipelineErrMsg = "open_dst_failed";
            return false;
        }
        r.muxer = OH_AVMuxer_Create(r.dstFd, AV_OUTPUT_FORMAT_M4A);
        if (r.muxer == nullptr) {
            pipelineError = true;
            pipelineErrMsg = "create_muxer_failed";
            return false;
        }

        OH_AVFormat* fileFmt = OH_AVFormat_Create();
        if (fileFmt != nullptr) {
            OH_AVFormat_SetIntValue(fileFmt, OH_MD_KEY_ENABLE_MOOV_FRONT, 1);
            OH_AVMuxer_SetFormat(r.muxer, fileFmt);
            OH_AVFormat_Destroy(fileFmt);
        }

        const int32_t freqIdx = SampleRateToAdtsFreqIndex(encSampleRate);
        uint8_t asc[2];
        asc[0] = static_cast<uint8_t>((2 << 3) | ((freqIdx >> 1) & 0x07));
        asc[1] = static_cast<uint8_t>(((freqIdx & 0x01) << 7) | ((encChannels & 0x0F) << 3));

        OH_AVFormat* muxTrackFmt = OH_AVFormat_CreateAudioFormat(
            OH_AVCODEC_MIMETYPE_AUDIO_AAC, encSampleRate, encChannels
        );
        if (muxTrackFmt == nullptr) {
            pipelineError = true;
            pipelineErrMsg = "create_mux_track_fmt_failed";
            return false;
        }
        OH_AVFormat_SetIntValue(muxTrackFmt, OH_MD_KEY_PROFILE, AAC_PROFILE_LC);
        OH_AVFormat_SetLongValue(muxTrackFmt, OH_MD_KEY_BITRATE, static_cast<int64_t>(clampedBitrate));
        OH_AVFormat_SetBuffer(muxTrackFmt, OH_MD_KEY_CODEC_CONFIG, asc, sizeof(asc));

        OH_AVErrCode addRet = OH_AVMuxer_AddTrack(r.muxer, &muxAudioTrackId, muxTrackFmt);
        OH_AVFormat_Destroy(muxTrackFmt);
        if (addRet != AV_ERR_OK || muxAudioTrackId < 0) {
            pipelineError = true;
            pipelineErrMsg = "mux_add_track_failed:" + std::to_string(addRet);
            return false;
        }
        if (OH_AVMuxer_Start(r.muxer) != AV_ERR_OK) {
            pipelineError = true;
            pipelineErrMsg = "mux_start_failed";
            return false;
        }
        r.muxerStarted = true;

        r.muxBuf = OH_AVBuffer_Create(16384);
        if (r.muxBuf == nullptr) {
            pipelineError = true;
            pipelineErrMsg = "alloc_mux_buf_failed";
            return false;
        }

        encoderReady = true;
        return true;
    };

    auto drainEncoderOutputs = [&](bool waitUntilEos) -> bool {
        if (!encoderReady || r.encoder == nullptr || r.muxer == nullptr) {
            return true;
        }
        int32_t idleTimeouts = 0;
        while (true) {
            uint32_t outIdx = 0;
            OH_AVErrCode qRet = OH_AudioCodec_QueryOutputBuffer(
                r.encoder, &outIdx, waitUntilEos ? kSyncQueryTimeoutUs : 0
            );
            if (qRet == AV_ERR_TRY_AGAIN_LATER) {
                if (!waitUntilEos) {
                    return true;
                }
                idleTimeouts++;
                if (idleTimeouts >= kMaxConsecutiveTimeouts) {
                    return true;
                }
                continue;
            }
            if (qRet == AV_ERR_STREAM_CHANGED) {
                continue;
            }
            if (qRet != AV_ERR_OK) {
                pipelineError = true;
                pipelineErrMsg = "enc_query_out_failed:" + std::to_string(qRet);
                return false;
            }
            idleTimeouts = 0;

            OH_AVBuffer* outBuf = OH_AudioCodec_GetOutputBuffer(r.encoder, outIdx);
            OH_AVCodecBufferAttr attr {};
            if (outBuf != nullptr && OH_AVBuffer_GetBufferAttr(outBuf, &attr) == AV_ERR_OK) {
                if ((attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
                    OH_AudioCodec_FreeOutputBuffer(r.encoder, outIdx);
                    return true;
                }
                if ((attr.flags & AVCODEC_BUFFER_FLAGS_CODEC_DATA) == 0 && attr.size > 0 && !budgetHit) {
                    uint8_t* rawPtr = OH_AVBuffer_GetAddr(outBuf);
                    if (rawPtr != nullptr) {
                        const uint8_t* payload = rawPtr + attr.offset;
                        int32_t payloadSize = attr.size;
                        // HarmonyOS AAC 编码器默认输出 7/9 字节 ADTS 头；封装进 M4A 须剥离 ADTS 头保留裸 AAC 帧
                        if (payloadSize > 7 && payload[0] == 0xFF && (payload[1] & 0xF0) == 0xF0) {
                            const int32_t hdrLen = (payload[1] & 0x01) ? 7 : 9;
                            if (payloadSize > hdrLen) {
                                payload += hdrLen;
                                payloadSize -= hdrLen;
                            }
                        }
                        if (muxByteBudget > 0 && (muxedPayloadBytes + payloadSize) > muxByteBudget) {
                            budgetHit = true;
                            res.truncated = true;
                        } else if (payloadSize > 0 && payloadSize <= OH_AVBuffer_GetCapacity(r.muxBuf)) {
                            uint8_t* dstPtr = OH_AVBuffer_GetAddr(r.muxBuf);
                            if (dstPtr != nullptr) {
                                std::memcpy(dstPtr, payload, static_cast<size_t>(payloadSize));
                                const int64_t computedPtsUs =
                                    (muxedFrameCount * static_cast<int64_t>(kAacLcFrameSamples) * 1000000) /
                                    std::max<int32_t>(1, encSampleRate);
                                const int64_t safePtsUs =
                                    (attr.pts > lastMuxPtsUs) ? attr.pts : std::max<int64_t>(computedPtsUs, lastMuxPtsUs + 1);
                                OH_AVCodecBufferAttr muxAttr {};
                                muxAttr.offset = 0;
                                muxAttr.size = payloadSize;
                                muxAttr.pts = safePtsUs;
                                muxAttr.flags = AVCODEC_BUFFER_FLAGS_SYNC_FRAME;
                                OH_AVBuffer_SetBufferAttr(r.muxBuf, &muxAttr);
                                OH_AVErrCode wRet = OH_AVMuxer_WriteSampleBuffer(
                                    r.muxer, static_cast<uint32_t>(muxAudioTrackId), r.muxBuf
                                );
                                if (wRet != AV_ERR_OK) {
                                    OH_AudioCodec_FreeOutputBuffer(r.encoder, outIdx);
                                    pipelineError = true;
                                    pipelineErrMsg = "mux_write_failed:" + std::to_string(wRet);
                                    return false;
                                }
                                muxedPayloadBytes += payloadSize;
                                muxedFrameCount++;
                                lastMuxPtsUs = safePtsUs;
                            }
                        }
                    }
                }
            }
            OH_AudioCodec_FreeOutputBuffer(r.encoder, outIdx);
            if (budgetHit) {
                return true;
            }
        }
    };

    auto pushEncoderFrames = [&](bool flushFinal) -> bool {
        if (!encoderReady || r.encoder == nullptr) {
            return true;
        }
        const size_t frameSamples = static_cast<size_t>(kAacLcFrameSamples) * static_cast<size_t>(encChannels);
        size_t consumed = 0;

        auto pushOneBuffer = [&](const int16_t* samples, size_t count, bool isEos) -> bool {
            int32_t waitCount = 0;
            uint32_t inIdx = 0;
            while (true) {
                OH_AVErrCode qRet = OH_AudioCodec_QueryInputBuffer(r.encoder, &inIdx, kSyncQueryTimeoutUs);
                if (qRet == AV_ERR_OK) {
                    break;
                }
                if (qRet == AV_ERR_TRY_AGAIN_LATER) {
                    if (!drainEncoderOutputs(false)) {
                        return false;
                    }
                    if (budgetHit) {
                        return true;
                    }
                    waitCount++;
                    if (waitCount >= kMaxConsecutiveTimeouts) {
                        pipelineError = true;
                        pipelineErrMsg = "enc_input_timeout";
                        return false;
                    }
                    continue;
                }
                pipelineError = true;
                pipelineErrMsg = "enc_query_in_failed:" + std::to_string(qRet);
                return false;
            }

            OH_AVBuffer* inBuf = OH_AudioCodec_GetInputBuffer(r.encoder, inIdx);
            if (inBuf == nullptr) {
                pipelineError = true;
                pipelineErrMsg = "enc_get_in_buf_null";
                return false;
            }
            OH_AVCodecBufferAttr inAttr {};
            inAttr.offset = 0;
            inAttr.pts = (encodedSampleFrames * 1000000LL) / encSampleRate;

            if (isEos) {
                inAttr.size = 0;
                inAttr.flags = AVCODEC_BUFFER_FLAGS_EOS;
            } else {
                const int32_t bytesNeeded = static_cast<int32_t>(frameSamples * sizeof(int16_t));
                const int32_t cap = OH_AVBuffer_GetCapacity(inBuf);
                if (cap < bytesNeeded) {
                    pipelineError = true;
                    pipelineErrMsg = "enc_in_cap_too_small";
                    return false;
                }
                uint8_t* dst = OH_AVBuffer_GetAddr(inBuf);
                if (dst == nullptr) {
                    pipelineError = true;
                    pipelineErrMsg = "enc_in_addr_null";
                    return false;
                }
                const size_t copyBytes = std::min(count, frameSamples) * sizeof(int16_t);
                if (copyBytes > 0 && samples != nullptr) {
                    std::memcpy(dst, samples, copyBytes);
                }
                if (copyBytes < static_cast<size_t>(bytesNeeded)) {
                    std::memset(dst + copyBytes, 0, static_cast<size_t>(bytesNeeded) - copyBytes);
                }
                inAttr.size = bytesNeeded;
                inAttr.flags = AVCODEC_BUFFER_FLAGS_NONE;
                encodedSampleFrames += kAacLcFrameSamples;
            }

            OH_AVBuffer_SetBufferAttr(inBuf, &inAttr);
            OH_AVErrCode pRet = OH_AudioCodec_PushInputBuffer(r.encoder, inIdx);
            if (pRet != AV_ERR_OK) {
                pipelineError = true;
                pipelineErrMsg = "enc_push_in_failed:" + std::to_string(pRet);
                return false;
            }
            return drainEncoderOutputs(false);
        };

        while (!budgetHit && (pcmFifo.size() - consumed) >= frameSamples) {
            if (!pushOneBuffer(pcmFifo.data() + consumed, frameSamples, false)) {
                return false;
            }
            consumed += frameSamples;
        }
        if (consumed > 0) {
            pcmFifo.erase(pcmFifo.begin(), pcmFifo.begin() + static_cast<std::ptrdiff_t>(consumed));
        }

        if (flushFinal && !budgetHit) {
            if (!pcmFifo.empty()) {
                if (!pushOneBuffer(pcmFifo.data(), pcmFifo.size(), false)) {
                    return false;
                }
                pcmFifo.clear();
            }
            if (!budgetHit) {
                if (!pushOneBuffer(nullptr, 0, true)) {
                    return false;
                }
                if (!drainEncoderOutputs(true)) {
                    return false;
                }
            }
        }
        return true;
    };

    auto drainDecoderOutputs = [&](bool waitUntilEos) -> bool {
        int32_t idleTimeouts = 0;
        while (!budgetHit && !pipelineError) {
            uint32_t outIdx = 0;
            OH_AVErrCode qRet = OH_AudioCodec_QueryOutputBuffer(
                r.decoder, &outIdx, waitUntilEos ? kSyncQueryTimeoutUs : 0
            );
            if (qRet == AV_ERR_TRY_AGAIN_LATER) {
                if (!waitUntilEos) {
                    return true;
                }
                idleTimeouts++;
                if (idleTimeouts >= kMaxConsecutiveTimeouts) {
                    return true;
                }
                continue;
            }
            if (qRet == AV_ERR_STREAM_CHANGED) {
                refreshDecoderFormat();
                continue;
            }
            if (qRet != AV_ERR_OK) {
                pipelineError = true;
                pipelineErrMsg = "dec_query_out_failed:" + std::to_string(qRet);
                return false;
            }
            idleTimeouts = 0;

            OH_AVBuffer* outBuf = OH_AudioCodec_GetOutputBuffer(r.decoder, outIdx);
            OH_AVCodecBufferAttr attr {};
            if (outBuf != nullptr && OH_AVBuffer_GetBufferAttr(outBuf, &attr) == AV_ERR_OK) {
                if ((attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
                    OH_AudioCodec_FreeOutputBuffer(r.decoder, outIdx);
                    return true;
                }
                if (attr.size > 0) {
                    if (!ensureEncoderAndMuxer()) {
                        OH_AudioCodec_FreeOutputBuffer(r.decoder, outIdx);
                        return false;
                    }
                    uint8_t* pcmPtr = OH_AVBuffer_GetAddr(outBuf);
                    if (pcmPtr != nullptr) {
                        AppendDecodedPcmAsS16(
                            pcmPtr + attr.offset,
                            attr.size,
                            decSampleFormat,
                            decChannels,
                            encChannels,
                            decimateFactor,
                            pcmFifo
                        );
                    }
                }
            }
            OH_AudioCodec_FreeOutputBuffer(r.decoder, outIdx);

            if (!pushEncoderFrames(false)) {
                return false;
            }
        }
        return !pipelineError;
    };

    // 主循环：解封装 -> 解码 -> PCM FIFO -> AAC 64kbps 编码 -> M4A 封装
    bool demuxEos = false;
    while (!demuxEos && !budgetHit && !pipelineError) {
        uint32_t decInIdx = 0;
        int32_t waitCount = 0;
        while (true) {
            OH_AVErrCode qRet = OH_AudioCodec_QueryInputBuffer(r.decoder, &decInIdx, kSyncQueryTimeoutUs);
            if (qRet == AV_ERR_OK) {
                break;
            }
            if (qRet == AV_ERR_TRY_AGAIN_LATER) {
                if (!drainDecoderOutputs(false)) {
                    break;
                }
                if (budgetHit) {
                    break;
                }
                waitCount++;
                if (waitCount >= kMaxConsecutiveTimeouts) {
                    pipelineError = true;
                    pipelineErrMsg = "dec_input_timeout";
                    break;
                }
                continue;
            }
            pipelineError = true;
            pipelineErrMsg = "dec_query_in_failed:" + std::to_string(qRet);
            break;
        }
        if (pipelineError || budgetHit) {
            break;
        }

        OH_AVBuffer* decInBuf = OH_AudioCodec_GetInputBuffer(r.decoder, decInIdx);
        if (decInBuf == nullptr) {
            pipelineError = true;
            pipelineErrMsg = "dec_get_in_buf_null";
            break;
        }

        OH_AVErrCode readRet = OH_AVDemuxer_ReadSampleBuffer(
            r.demuxer, static_cast<uint32_t>(audioTrackIdx), decInBuf
        );
        if (readRet != AV_ERR_OK) {
            // 部分分片末尾遇到非致命读错误但已产出有效音频时视为提早 EOS
            OH_AVCodecBufferAttr eosAttr {};
            eosAttr.size = 0;
            eosAttr.offset = 0;
            eosAttr.pts = 0;
            eosAttr.flags = AVCODEC_BUFFER_FLAGS_EOS;
            OH_AVBuffer_SetBufferAttr(decInBuf, &eosAttr);
            OH_AudioCodec_PushInputBuffer(r.decoder, decInIdx);
            demuxEos = true;
        } else {
            OH_AVCodecBufferAttr sampleAttr {};
            if (OH_AVBuffer_GetBufferAttr(decInBuf, &sampleAttr) == AV_ERR_OK &&
                (sampleAttr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
                demuxEos = true;
            }
            OH_AVErrCode pRet = OH_AudioCodec_PushInputBuffer(r.decoder, decInIdx);
            if (pRet != AV_ERR_OK) {
                pipelineError = true;
                pipelineErrMsg = "dec_push_in_failed:" + std::to_string(pRet);
                break;
            }
        }

        if (!drainDecoderOutputs(false)) {
            break;
        }
    }

    if (!pipelineError && !budgetHit) {
        drainDecoderOutputs(true);
        if (!pipelineError) {
            pushEncoderFrames(true);
        }
    }

    if (r.muxer != nullptr && r.muxerStarted) {
        OH_AVErrCode stopRet = OH_AVMuxer_Stop(r.muxer);
        r.muxerStarted = false;
        if (stopRet != AV_ERR_OK && !pipelineError) {
            pipelineError = true;
            pipelineErrMsg = "mux_stop_failed:" + std::to_string(stopRet);
        }
    }

    if (pipelineError || !encoderReady || muxedPayloadBytes <= 0) {
        res.ok = false;
        res.error = !pipelineErrMsg.empty() ? pipelineErrMsg : "no_encoded_output";
        OH_LOG_Print(LOG_APP, LOG_WARN, kLogDomain, kLogTag, "TranscodeAudioToAacFile failed: %{public}s", res.error.c_str());
        cleanupFailedDst();
        return res;
    }

    struct stat dstSt {};
    if (r.dstFd >= 0 && fstat(r.dstFd, &dstSt) == 0 && dstSt.st_size > 0) {
        res.outputBytes = static_cast<int64_t>(dstSt.st_size);
    } else {
        res.ok = false;
        res.error = "dst_stat_empty";
        cleanupFailedDst();
        return res;
    }

    const int64_t durationFromFramesMs = (encodedSampleFrames * 1000) / std::max<int32_t>(1, encSampleRate);
    res.durationMs = std::max<int64_t>(lastMuxPtsUs > 0 ? (lastMuxPtsUs / 1000) : 0, durationFromFramesMs);
    res.ok = true;

    OH_LOG_Print(
        LOG_APP,
        LOG_INFO,
        kLogDomain,
        kLogTag,
        "TranscodeAudioToAacFile ok: src=%{public}lld dst=%{public}lld durMs=%{public}lld br=%{public}d trunc=%{public}d",
        static_cast<long long>(srcSt.st_size),
        static_cast<long long>(res.outputBytes),
        static_cast<long long>(res.durationMs),
        clampedBitrate,
        res.truncated ? 1 : 0
    );
    return res;
}

} // namespace balabala_audio
