#ifndef BALABALA_AUDIO_TRANSCODER_H
#define BALABALA_AUDIO_TRANSCODER_H

#include <cstdint>
#include <string>

namespace balabala_audio {

struct AudioTranscodeResult {
    bool ok = false;
    int64_t outputBytes = 0;
    int64_t durationMs = 0;
    bool truncated = false;
    int64_t sourceBitrateBps = 0;
    std::string error;
};

/**
 * 使用 HarmonyOS 原生 AVCodecKit（OH_AVSource + OH_AVDemuxer + OH_AudioCodec 同步模式 + OH_AVMuxer）
 * 将任意受支持容器中的主音轨重编码为指定码率（默认 64kbps）的 AAC-LC (.m4a) 文件。
 * - maxOutputBytes > 0 时在逼近上限前优雅封装结束（保证 moov 完整）并置 truncated = true；
 * - 任一环节失败时自动清理半成品目标文件，交由上层无损回退原音轨。
 */
AudioTranscodeResult TranscodeAudioToAacFile(
    const std::string& srcPath,
    const std::string& dstPath,
    int32_t targetBitrateBps,
    int64_t maxOutputBytes
);

} // namespace balabala_audio

#endif // BALABALA_AUDIO_TRANSCODER_H
