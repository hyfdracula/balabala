#include "mp4_remuxer.h"

#include <algorithm>
#include <cstring>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

#include <hilog/log.h>
#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avdemuxer.h>
#include <multimedia/player_framework/native_averrors.h>
#include <multimedia/player_framework/native_avformat.h>
#include <multimedia/player_framework/native_avmuxer.h>
#include <multimedia/player_framework/native_avsource.h>

namespace balabala_remux {

namespace {

constexpr unsigned int kLogDomain = 0x0000;
constexpr const char* kLogTag = "BalaMp4Remux";

bool IsSupportedVideoMime(const std::string& mime) {
    return mime == OH_AVCODEC_MIMETYPE_VIDEO_AVC || mime == OH_AVCODEC_MIMETYPE_VIDEO_HEVC;
}

bool IsSupportedAudioMime(const std::string& mime) {
    return mime == OH_AVCODEC_MIMETYPE_AUDIO_AAC || mime == OH_AVCODEC_MIMETYPE_AUDIO_MPEG;
}

struct RemuxResources {
    int videoFd = -1;
    int audioFd = -1;
    int outFd = -1;
    OH_AVSource* videoSource = nullptr;
    OH_AVDemuxer* videoDemuxer = nullptr;
    OH_AVSource* audioSource = nullptr;
    OH_AVDemuxer* audioDemuxer = nullptr;
    OH_AVFormat* videoSrcTrackFmt = nullptr;
    OH_AVMuxer* muxer = nullptr;
    OH_AVBuffer* videoBuf = nullptr;
    OH_AVBuffer* audioBuf = nullptr;
    bool muxerStarted = false;

    ~RemuxResources() {
        if (videoBuf != nullptr) {
            OH_AVBuffer_Destroy(videoBuf);
            videoBuf = nullptr;
        }
        if (audioBuf != nullptr) {
            OH_AVBuffer_Destroy(audioBuf);
            audioBuf = nullptr;
        }
        if (muxer != nullptr) {
            if (muxerStarted) {
                OH_AVMuxer_Stop(muxer);
                muxerStarted = false;
            }
            OH_AVMuxer_Destroy(muxer);
            muxer = nullptr;
        }
        if (videoSrcTrackFmt != nullptr) {
            OH_AVFormat_Destroy(videoSrcTrackFmt);
            videoSrcTrackFmt = nullptr;
        }
        if (audioDemuxer != nullptr) {
            OH_AVDemuxer_Destroy(audioDemuxer);
            audioDemuxer = nullptr;
        }
        if (audioSource != nullptr) {
            OH_AVSource_Destroy(audioSource);
            audioSource = nullptr;
        }
        if (videoDemuxer != nullptr) {
            OH_AVDemuxer_Destroy(videoDemuxer);
            videoDemuxer = nullptr;
        }
        if (videoSource != nullptr) {
            OH_AVSource_Destroy(videoSource);
            videoSource = nullptr;
        }
        if (outFd >= 0) {
            close(outFd);
            outFd = -1;
        }
        if (audioFd >= 0) {
            close(audioFd);
            audioFd = -1;
        }
        if (videoFd >= 0) {
            close(videoFd);
            videoFd = -1;
        }
    }
};

struct PendingSample {
    bool ready = false;
    bool eof = false;
    int64_t sortKeyUs = 0;
    int64_t ptsUs = 0;
    int64_t dtsUs = 0;
    bool hasDts = false;
    OH_AVCodecBufferAttr attr {};
};

bool ReadNextSample(
    OH_AVDemuxer* demuxer,
    uint32_t srcTrackIdx,
    OH_AVBuffer* buf,
    bool stripAdtsIfPresent,
    PendingSample& out,
    std::string& errOut,
    const char* trackLabel
) {
    out.ready = false;
    while (true) {
        OH_AVErrCode ret = OH_AVDemuxer_ReadSampleBuffer(demuxer, srcTrackIdx, buf);
        if (ret != AV_ERR_OK) {
            errOut = std::string(trackLabel) + "_read_failed:" + std::to_string(ret);
            return false;
        }
        OH_AVCodecBufferAttr attr {};
        if (OH_AVBuffer_GetBufferAttr(buf, &attr) != AV_ERR_OK) {
            errOut = std::string(trackLabel) + "_get_attr_failed";
            return false;
        }
        if ((attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0) {
            out.eof = true;
            out.ready = false;
            return true;
        }
        if (attr.size <= 0) {
            continue;
        }
        if (stripAdtsIfPresent && attr.size > 7) {
            uint8_t* raw = OH_AVBuffer_GetAddr(buf);
            if (raw != nullptr) {
                const uint8_t* p = raw + attr.offset;
                if (p[0] == 0xFF && (p[1] & 0xF0) == 0xF0) {
                    const int32_t hdrLen = (p[1] & 0x01) ? 7 : 9;
                    if (attr.size > hdrLen) {
                        attr.offset += hdrLen;
                        attr.size -= hdrLen;
                        OH_AVBuffer_SetBufferAttr(buf, &attr);
                    }
                }
            }
        }
        int64_t dtsUs = attr.pts;
        bool hasDts = false;
        OH_AVFormat* param = OH_AVBuffer_GetParameter(buf);
        if (param != nullptr) {
            int64_t parsedDts = 0;
            if (OH_AVFormat_GetLongValue(param, OH_MD_KEY_DECODING_TIMESTAMP, &parsedDts)) {
                dtsUs = parsedDts;
                hasDts = true;
            }
            OH_AVFormat_Destroy(param);
        }
        out.ready = true;
        out.eof = false;
        out.attr = attr;
        out.ptsUs = attr.pts;
        out.dtsUs = dtsUs;
        out.hasDts = hasDts;
        out.sortKeyUs = hasDts ? dtsUs : attr.pts;
        return true;
    }
}

OH_AVFormat* BuildManualVideoFormat(
    const std::string& videoMime,
    int32_t videoWidth,
    int32_t videoHeight,
    double videoFrameRate,
    int64_t videoBitrate,
    bool hasVideoProfile,
    int32_t videoProfile,
    const std::vector<uint8_t>& videoCodecConfig,
    bool hasColorPrimaries,
    bool hasColorTransfer,
    bool hasColorMatrix,
    bool hasColorRange,
    int32_t colorPrimaries,
    int32_t colorTransfer,
    int32_t colorMatrix,
    int32_t colorRange,
    int32_t isHdrVivid,
    int32_t videoDelay
) {
    OH_AVFormat* fmt = OH_AVFormat_CreateVideoFormat(videoMime.c_str(), videoWidth, videoHeight);
    if (fmt == nullptr) {
        return nullptr;
    }
    OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_TRACK_TYPE, MEDIA_TYPE_VID);
    if (videoFrameRate > 0.0) {
        OH_AVFormat_SetDoubleValue(fmt, OH_MD_KEY_FRAME_RATE, videoFrameRate);
    }
    if (videoBitrate > 0) {
        OH_AVFormat_SetLongValue(fmt, OH_MD_KEY_BITRATE, videoBitrate);
    }
    if (hasVideoProfile && videoProfile >= 0) {
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_PROFILE, videoProfile);
    }
    if (videoDelay > 0) {
        OH_AVFormat_SetIntValue(fmt, "video_delay", videoDelay);
    }
    if (!videoCodecConfig.empty()) {
        OH_AVFormat_SetBuffer(fmt, OH_MD_KEY_CODEC_CONFIG, videoCodecConfig.data(), videoCodecConfig.size());
    }
    if (hasColorPrimaries && hasColorTransfer && hasColorMatrix &&
        colorPrimaries > 0 && colorTransfer > 0 && colorMatrix > 0) {
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_COLOR_PRIMARIES, colorPrimaries);
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_TRANSFER_CHARACTERISTICS, colorTransfer);
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_MATRIX_COEFFICIENTS, colorMatrix);
        if (hasColorRange && (colorRange == 0 || colorRange == 1)) {
            OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_RANGE_FLAG, colorRange);
        }
    }
    if (videoMime == OH_AVCODEC_MIMETYPE_VIDEO_HEVC && isHdrVivid == 1) {
        OH_AVFormat_SetIntValue(fmt, OH_MD_KEY_VIDEO_IS_HDR_VIVID, 1);
    }
    return fmt;
}

} // namespace

Mp4RemuxResult MuxDashFilesToMp4(
    const std::string& videoPath,
    const std::string& audioPath,
    const std::string& outputPath
) {
    Mp4RemuxResult res;
    if (videoPath.empty() || outputPath.empty()) {
        res.error = "empty_path";
        return res;
    }

    auto cleanupFailedOut = [&]() {
        unlink(outputPath.c_str());
    };

    RemuxResources r;

    // 1. Open and inspect video source
    r.videoFd = open(videoPath.c_str(), O_RDONLY);
    if (r.videoFd < 0) {
        res.error = "open_video_failed";
        return res;
    }
    struct stat vSt {};
    if (fstat(r.videoFd, &vSt) != 0 || vSt.st_size < 64) {
        res.error = "video_stat_invalid";
        return res;
    }
    r.videoSource = OH_AVSource_CreateWithFD(r.videoFd, 0, static_cast<int64_t>(vSt.st_size));
    if (r.videoSource == nullptr) {
        res.error = "create_video_source_failed";
        return res;
    }

    OH_AVFormat* vSrcFmt = OH_AVSource_GetSourceFormat(r.videoSource);
    if (vSrcFmt == nullptr) {
        res.error = "get_video_source_format_failed";
        return res;
    }
    int32_t vTrackCount = 0;
    OH_AVFormat_GetIntValue(vSrcFmt, OH_MD_KEY_TRACK_COUNT, &vTrackCount);
    int64_t vSourceDurUs = 0;
    OH_AVFormat_GetLongValue(vSrcFmt, OH_MD_KEY_DURATION, &vSourceDurUs);
    OH_AVFormat_Destroy(vSrcFmt);

    int32_t videoSrcTrackIdx = -1;
    std::string videoMime;
    int32_t videoWidth = 0;
    int32_t videoHeight = 0;
    double videoFrameRate = 0.0;
    int64_t videoBitrate = 0;
    int32_t videoProfile = -1;
    bool hasVideoProfile = false;
    int32_t videoRotation = 0;
    int32_t videoDelay = 0;
    int32_t colorPrimaries = 0;
    int32_t colorTransfer = 0;
    int32_t colorMatrix = 0;
    int32_t colorRange = -1;
    int32_t isHdrVivid = 0;
    bool hasColorPrimaries = false;
    bool hasColorTransfer = false;
    bool hasColorMatrix = false;
    bool hasColorRange = false;
    std::vector<uint8_t> videoCodecConfig;

    for (int32_t i = 0; i < vTrackCount; ++i) {
        OH_AVFormat* tf = OH_AVSource_GetTrackFormat(r.videoSource, static_cast<uint32_t>(i));
        if (tf == nullptr) {
            continue;
        }
        int32_t trackType = -1;
        OH_AVFormat_GetIntValue(tf, OH_MD_KEY_TRACK_TYPE, &trackType);
        if (trackType == MEDIA_TYPE_VID) {
            videoSrcTrackIdx = i;
            r.videoSrcTrackFmt = tf;
            const char* mimePtr = nullptr;
            if (OH_AVFormat_GetStringValue(tf, OH_MD_KEY_CODEC_MIME, &mimePtr) && mimePtr != nullptr) {
                videoMime = mimePtr;
            }
            OH_AVFormat_GetIntValue(tf, OH_MD_KEY_WIDTH, &videoWidth);
            OH_AVFormat_GetIntValue(tf, OH_MD_KEY_HEIGHT, &videoHeight);
            double fpsD = 0.0;
            float fpsF = 0.0f;
            if (OH_AVFormat_GetDoubleValue(tf, OH_MD_KEY_FRAME_RATE, &fpsD) && fpsD > 0.0 && fpsD < 1000.0) {
                videoFrameRate = fpsD;
            } else if (OH_AVFormat_GetFloatValue(tf, OH_MD_KEY_FRAME_RATE, &fpsF) && fpsF > 0.0f && fpsF < 1000.0f) {
                videoFrameRate = static_cast<double>(fpsF);
            }
            OH_AVFormat_GetLongValue(tf, OH_MD_KEY_BITRATE, &videoBitrate);
            if (OH_AVFormat_GetIntValue(tf, OH_MD_KEY_PROFILE, &videoProfile)) {
                hasVideoProfile = true;
            }
            OH_AVFormat_GetIntValue(tf, OH_MD_KEY_ROTATION, &videoRotation);
            OH_AVFormat_GetIntValue(tf, "video_delay", &videoDelay);
            hasColorPrimaries = OH_AVFormat_GetIntValue(tf, OH_MD_KEY_COLOR_PRIMARIES, &colorPrimaries);
            hasColorTransfer = OH_AVFormat_GetIntValue(tf, OH_MD_KEY_TRANSFER_CHARACTERISTICS, &colorTransfer);
            hasColorMatrix = OH_AVFormat_GetIntValue(tf, OH_MD_KEY_MATRIX_COEFFICIENTS, &colorMatrix);
            hasColorRange = OH_AVFormat_GetIntValue(tf, OH_MD_KEY_RANGE_FLAG, &colorRange);
            OH_AVFormat_GetIntValue(tf, OH_MD_KEY_VIDEO_IS_HDR_VIVID, &isHdrVivid);

            uint8_t* cfgAddr = nullptr;
            size_t cfgSize = 0;
            if (OH_AVFormat_GetBuffer(tf, OH_MD_KEY_CODEC_CONFIG, &cfgAddr, &cfgSize) &&
                cfgAddr != nullptr && cfgSize > 0 && cfgSize <= 65536) {
                videoCodecConfig.assign(cfgAddr, cfgAddr + cfgSize);
            }
            break;
        }
        OH_AVFormat_Destroy(tf);
    }

    if (videoSrcTrackIdx < 0 || r.videoSrcTrackFmt == nullptr || videoMime.empty() || videoWidth <= 0 || videoHeight <= 0) {
        res.error = "no_valid_video_track";
        return res;
    }
    if (!IsSupportedVideoMime(videoMime)) {
        res.error = "unsupported_video_mime:" + videoMime;
        return res;
    }

    r.videoDemuxer = OH_AVDemuxer_CreateWithSource(r.videoSource);
    if (r.videoDemuxer == nullptr ||
        OH_AVDemuxer_SelectTrackByID(r.videoDemuxer, static_cast<uint32_t>(videoSrcTrackIdx)) != AV_ERR_OK) {
        res.error = "create_video_demuxer_failed";
        return res;
    }

    // 2. Open and inspect optional audio source
    bool hasAudio = false;
    int32_t audioSrcTrackIdx = -1;
    std::string audioMime;
    int32_t audioSampleRate = 0;
    int32_t audioChannels = 0;
    int64_t audioChannelLayout = 0;
    int64_t audioBitrate = 0;
    int32_t audioProfile = -1;
    bool hasAudioProfile = false;
    int32_t audioIsAdts = 0;
    std::vector<uint8_t> audioCodecConfig;

    if (!audioPath.empty()) {
        r.audioFd = open(audioPath.c_str(), O_RDONLY);
        if (r.audioFd < 0) {
            res.error = "open_audio_failed";
            return res;
        }
        struct stat aSt {};
        if (fstat(r.audioFd, &aSt) != 0 || aSt.st_size < 32) {
            res.error = "audio_stat_invalid";
            return res;
        }
        r.audioSource = OH_AVSource_CreateWithFD(r.audioFd, 0, static_cast<int64_t>(aSt.st_size));
        if (r.audioSource == nullptr) {
            res.error = "create_audio_source_failed";
            return res;
        }
        OH_AVFormat* aSrcFmt = OH_AVSource_GetSourceFormat(r.audioSource);
        if (aSrcFmt == nullptr) {
            res.error = "get_audio_source_format_failed";
            return res;
        }
        int32_t aTrackCount = 0;
        OH_AVFormat_GetIntValue(aSrcFmt, OH_MD_KEY_TRACK_COUNT, &aTrackCount);
        OH_AVFormat_Destroy(aSrcFmt);

        for (int32_t i = 0; i < aTrackCount; ++i) {
            OH_AVFormat* tf = OH_AVSource_GetTrackFormat(r.audioSource, static_cast<uint32_t>(i));
            if (tf == nullptr) {
                continue;
            }
            int32_t trackType = -1;
            OH_AVFormat_GetIntValue(tf, OH_MD_KEY_TRACK_TYPE, &trackType);
            if (trackType == MEDIA_TYPE_AUD) {
                audioSrcTrackIdx = i;
                const char* mimePtr = nullptr;
                if (OH_AVFormat_GetStringValue(tf, OH_MD_KEY_CODEC_MIME, &mimePtr) && mimePtr != nullptr) {
                    audioMime = mimePtr;
                }
                OH_AVFormat_GetIntValue(tf, OH_MD_KEY_AUD_SAMPLE_RATE, &audioSampleRate);
                OH_AVFormat_GetIntValue(tf, OH_MD_KEY_AUD_CHANNEL_COUNT, &audioChannels);
                OH_AVFormat_GetLongValue(tf, OH_MD_KEY_CHANNEL_LAYOUT, &audioChannelLayout);
                OH_AVFormat_GetLongValue(tf, OH_MD_KEY_BITRATE, &audioBitrate);
                if (OH_AVFormat_GetIntValue(tf, OH_MD_KEY_PROFILE, &audioProfile)) {
                    hasAudioProfile = true;
                }
                OH_AVFormat_GetIntValue(tf, OH_MD_KEY_AAC_IS_ADTS, &audioIsAdts);

                uint8_t* cfgAddr = nullptr;
                size_t cfgSize = 0;
                if (OH_AVFormat_GetBuffer(tf, OH_MD_KEY_CODEC_CONFIG, &cfgAddr, &cfgSize) &&
                    cfgAddr != nullptr && cfgSize > 0 && cfgSize <= 4096) {
                    audioCodecConfig.assign(cfgAddr, cfgAddr + cfgSize);
                }
                OH_AVFormat_Destroy(tf);
                break;
            }
            OH_AVFormat_Destroy(tf);
        }

        if (audioSrcTrackIdx < 0 || audioMime.empty() || audioSampleRate <= 0 || audioChannels <= 0) {
            res.error = "no_valid_audio_track";
            return res;
        }
        if (!IsSupportedAudioMime(audioMime)) {
            res.error = "unsupported_audio_mime:" + audioMime;
            return res;
        }
        r.audioDemuxer = OH_AVDemuxer_CreateWithSource(r.audioSource);
        if (r.audioDemuxer == nullptr ||
            OH_AVDemuxer_SelectTrackByID(r.audioDemuxer, static_cast<uint32_t>(audioSrcTrackIdx)) != AV_ERR_OK) {
            res.error = "create_audio_demuxer_failed";
            return res;
        }
        hasAudio = true;
    }

    // 3. Create MP4 output muxer (must open fd with O_RDWR)
    r.outFd = open(outputPath.c_str(), O_RDWR | O_CREAT | O_TRUNC, 0644);
    if (r.outFd < 0) {
        res.error = "open_output_failed";
        return res;
    }
    r.muxer = OH_AVMuxer_Create(r.outFd, AV_OUTPUT_FORMAT_MPEG_4);
    if (r.muxer == nullptr) {
        res.error = "create_muxer_failed";
        cleanupFailedOut();
        return res;
    }

    if (videoRotation == 90 || videoRotation == 180 || videoRotation == 270) {
        OH_AVMuxer_SetRotation(r.muxer, videoRotation);
    }

    OH_AVFormat* fileFmt = OH_AVFormat_Create();
    if (fileFmt != nullptr) {
        OH_AVFormat_SetIntValue(fileFmt, OH_MD_KEY_ENABLE_MOOV_FRONT, 1);
        OH_AVMuxer_SetFormat(r.muxer, fileFmt);
        OH_AVFormat_Destroy(fileFmt);
    }

    // 4. Register video track:
    // Copy the demuxer's full track format via OH_AVFormat_Copy so Mpeg4Mux_mp4 receives the
    // exact B-frame reorder depth (video_delay), SAR, color primaries/transfer/matrix, HDR Vivid,
    // and trackType tags required for lossless stts/ctts generation without dropping B-frames.
    const char* vFmtDump = OH_AVFormat_DumpInfo(r.videoSrcTrackFmt);
    if (vFmtDump != nullptr) {
        OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag, "vSrcTrackFmt=%{public}s", vFmtDump);
    }

    int32_t muxVideoTrackId = -1;
    OH_AVErrCode vAddRet = AV_ERR_UNKNOWN;
    OH_AVFormat* copiedVideoFmt = OH_AVFormat_Create();
    if (copiedVideoFmt != nullptr && OH_AVFormat_Copy(copiedVideoFmt, r.videoSrcTrackFmt)) {
        vAddRet = OH_AVMuxer_AddTrack(r.muxer, &muxVideoTrackId, copiedVideoFmt);
    }
    if (copiedVideoFmt != nullptr) {
        OH_AVFormat_Destroy(copiedVideoFmt);
        copiedVideoFmt = nullptr;
    }
    if (vAddRet != AV_ERR_OK || muxVideoTrackId < 0) {
        OH_LOG_Print(
            LOG_APP, LOG_WARN, kLogDomain, kLogTag,
            "copied video format AddTrack ret=%{public}d, falling back to manual format (delay=%{public}d)",
            vAddRet, videoDelay
        );
        OH_AVFormat* manualVideoFmt = BuildManualVideoFormat(
            videoMime, videoWidth, videoHeight, videoFrameRate, videoBitrate,
            hasVideoProfile, videoProfile, videoCodecConfig,
            hasColorPrimaries, hasColorTransfer, hasColorMatrix, hasColorRange,
            colorPrimaries, colorTransfer, colorMatrix, colorRange,
            isHdrVivid, videoDelay
        );
        if (manualVideoFmt == nullptr) {
            res.error = "create_mux_video_format_failed";
            cleanupFailedOut();
            return res;
        }
        vAddRet = OH_AVMuxer_AddTrack(r.muxer, &muxVideoTrackId, manualVideoFmt);
        OH_AVFormat_Destroy(manualVideoFmt);
        if (vAddRet != AV_ERR_OK || muxVideoTrackId < 0) {
            res.error = "mux_add_video_track_failed:" + std::to_string(vAddRet);
            cleanupFailedOut();
            return res;
        }
    }

    // 5. Register optional audio track
    int32_t muxAudioTrackId = -1;
    if (hasAudio) {
        OH_AVFormat* muxAudioFmt = OH_AVFormat_CreateAudioFormat(audioMime.c_str(), audioSampleRate, audioChannels);
        if (muxAudioFmt == nullptr) {
            res.error = "create_mux_audio_format_failed";
            cleanupFailedOut();
            return res;
        }
        OH_AVFormat_SetIntValue(muxAudioFmt, OH_MD_KEY_TRACK_TYPE, MEDIA_TYPE_AUD);
        if (audioChannelLayout > 0) {
            OH_AVFormat_SetLongValue(muxAudioFmt, OH_MD_KEY_CHANNEL_LAYOUT, audioChannelLayout);
        }
        if (audioBitrate > 0) {
            OH_AVFormat_SetLongValue(muxAudioFmt, OH_MD_KEY_BITRATE, audioBitrate);
        }
        if (hasAudioProfile && audioProfile >= 0) {
            OH_AVFormat_SetIntValue(muxAudioFmt, OH_MD_KEY_PROFILE, audioProfile);
        }
        if (!audioCodecConfig.empty()) {
            OH_AVFormat_SetBuffer(
                muxAudioFmt, OH_MD_KEY_CODEC_CONFIG, audioCodecConfig.data(), audioCodecConfig.size()
            );
        }
        OH_AVErrCode aAddRet = OH_AVMuxer_AddTrack(r.muxer, &muxAudioTrackId, muxAudioFmt);
        OH_AVFormat_Destroy(muxAudioFmt);
        if (aAddRet != AV_ERR_OK || muxAudioTrackId < 0) {
            res.error = "mux_add_audio_track_failed:" + std::to_string(aAddRet);
            cleanupFailedOut();
            return res;
        }
    }

    OH_AVErrCode startRet = OH_AVMuxer_Start(r.muxer);
    if (startRet != AV_ERR_OK) {
        res.error = "mux_start_failed:" + std::to_string(startRet);
        cleanupFailedOut();
        return res;
    }
    r.muxerStarted = true;

    // 6. Allocate generous sample buffers (cover 4K / 8K I-frames cleanly)
    const int32_t maxDim = std::max(videoWidth, videoHeight);
    const int32_t videoBufCap = (maxDim >= 5000) ? (16 * 1024 * 1024)
        : ((maxDim >= 2500) ? (8 * 1024 * 1024) : (4 * 1024 * 1024));
    r.videoBuf = OH_AVBuffer_Create(videoBufCap);
    if (r.videoBuf == nullptr) {
        res.error = "alloc_video_buf_failed";
        cleanupFailedOut();
        return res;
    }
    if (hasAudio) {
        r.audioBuf = OH_AVBuffer_Create(512 * 1024);
        if (r.audioBuf == nullptr) {
            res.error = "alloc_audio_buf_failed";
            cleanupFailedOut();
            return res;
        }
    }

    OH_LOG_Print(
        LOG_APP, LOG_INFO, kLogDomain, kLogTag,
        "start remux video=%{public}s %{public}dx%{public}d fps=%{public}.2f delay=%{public}d cfg=%{public}zu hdr=%{public}d "
        "audio=%{public}s sr=%{public}d ch=%{public}d adts=%{public}d cfg=%{public}zu",
        videoMime.c_str(), videoWidth, videoHeight, videoFrameRate, videoDelay, videoCodecConfig.size(), isHdrVivid,
        hasAudio ? audioMime.c_str() : "none", audioSampleRate, audioChannels, audioIsAdts, audioCodecConfig.size()
    );

    // 7. Interleave video & audio samples in DTS order
    PendingSample vPending {};
    PendingSample aPending {};
    aPending.eof = !hasAudio;

    std::string ioErr;
    if (!ReadNextSample(r.videoDemuxer, static_cast<uint32_t>(videoSrcTrackIdx), r.videoBuf, false, vPending, ioErr, "video")) {
        res.error = ioErr;
        cleanupFailedOut();
        return res;
    }
    if (hasAudio) {
        if (!ReadNextSample(
                r.audioDemuxer, static_cast<uint32_t>(audioSrcTrackIdx), r.audioBuf, audioIsAdts == 1, aPending, ioErr, "audio"
            )) {
            res.error = ioErr;
            cleanupFailedOut();
            return res;
        }
    }

    int64_t maxPtsUs = 0;
    while (vPending.ready || aPending.ready) {
        const bool writeVideo = vPending.ready && (!aPending.ready || vPending.sortKeyUs <= aPending.sortKeyUs);
        if (writeVideo) {
            if (res.videoFrames < 4) {
                OH_LOG_Print(
                    LOG_APP, LOG_INFO, kLogDomain, kLogTag,
                    "vFrame#%{public}d pts=%{public}lld dts=%{public}lld hasDts=%{public}d flags=%{public}u size=%{public}d",
                    res.videoFrames,
                    static_cast<long long>(vPending.ptsUs),
                    static_cast<long long>(vPending.dtsUs),
                    vPending.hasDts ? 1 : 0,
                    vPending.attr.flags,
                    vPending.attr.size
                );
            }
            OH_AVErrCode wRet = OH_AVMuxer_WriteSampleBuffer(r.muxer, static_cast<uint32_t>(muxVideoTrackId), r.videoBuf);
            if (wRet != AV_ERR_OK) {
                OH_LOG_Print(
                    LOG_APP, LOG_ERROR, kLogDomain, kLogTag,
                    "write video failed ret=%{public}d frame=%{public}d pts=%{public}lld dts=%{public}lld",
                    wRet, res.videoFrames, static_cast<long long>(vPending.ptsUs), static_cast<long long>(vPending.dtsUs)
                );
                res.error = "mux_write_video_failed:" + std::to_string(wRet);
                cleanupFailedOut();
                return res;
            }
            res.videoFrames++;
            if (vPending.ptsUs > maxPtsUs) {
                maxPtsUs = vPending.ptsUs;
            }
            if (!ReadNextSample(
                    r.videoDemuxer, static_cast<uint32_t>(videoSrcTrackIdx), r.videoBuf, false, vPending, ioErr, "video"
                )) {
                res.error = ioErr;
                cleanupFailedOut();
                return res;
            }
        } else {
            OH_AVErrCode wRet = OH_AVMuxer_WriteSampleBuffer(r.muxer, static_cast<uint32_t>(muxAudioTrackId), r.audioBuf);
            if (wRet != AV_ERR_OK) {
                OH_LOG_Print(
                    LOG_APP, LOG_ERROR, kLogDomain, kLogTag,
                    "write audio failed ret=%{public}d frame=%{public}d pts=%{public}lld",
                    wRet, res.audioFrames, static_cast<long long>(aPending.ptsUs)
                );
                res.error = "mux_write_audio_failed:" + std::to_string(wRet);
                cleanupFailedOut();
                return res;
            }
            res.audioFrames++;
            if (aPending.ptsUs > maxPtsUs) {
                maxPtsUs = aPending.ptsUs;
            }
            if (!ReadNextSample(
                    r.audioDemuxer, static_cast<uint32_t>(audioSrcTrackIdx), r.audioBuf, audioIsAdts == 1, aPending, ioErr, "audio"
                )) {
                res.error = ioErr;
                cleanupFailedOut();
                return res;
            }
        }
    }

    if (res.videoFrames <= 0) {
        res.error = "empty_video_samples";
        cleanupFailedOut();
        return res;
    }

    OH_AVErrCode stopRet = OH_AVMuxer_Stop(r.muxer);
    r.muxerStarted = false;
    if (stopRet != AV_ERR_OK) {
        res.error = "mux_stop_failed:" + std::to_string(stopRet);
        cleanupFailedOut();
        return res;
    }

    struct stat outSt {};
    if (fstat(r.outFd, &outSt) != 0 || outSt.st_size <= 0) {
        res.error = "output_stat_empty";
        cleanupFailedOut();
        return res;
    }

    res.ok = true;
    res.outputBytes = static_cast<int64_t>(outSt.st_size);
    const int64_t finalDurUs = maxPtsUs > 0 ? maxPtsUs : vSourceDurUs;
    res.durationMs = finalDurUs > 0 ? (finalDurUs / 1000) : 0;

    OH_LOG_Print(
        LOG_APP, LOG_INFO, kLogDomain, kLogTag,
        "remux done vFrames=%{public}d aFrames=%{public}d srcVBytes=%{public}lld outBytes=%{public}lld durMs=%{public}lld",
        res.videoFrames, res.audioFrames,
        static_cast<long long>(vSt.st_size),
        static_cast<long long>(res.outputBytes),
        static_cast<long long>(res.durationMs)
    );
    return res;
}

} // namespace balabala_remux
