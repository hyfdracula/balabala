#ifndef BALABALA_MP4_REMUXER_H
#define BALABALA_MP4_REMUXER_H

#include <cstdint>
#include <string>

namespace balabala_remux {

struct Mp4RemuxResult {
    bool ok = false;
    int64_t outputBytes = 0;
    int64_t durationMs = 0;
    int32_t videoFrames = 0;
    int32_t audioFrames = 0;
    std::string error;
};

/**
 * Losslessly remux separated DASH fMP4 (.m4s) video + optional audio files into a single
 * standard MP4 file using HarmonyOS native AVDemuxer + AVMuxer (zero re-encoding).
 *
 * Supported MP4 muxer codecs:
 * - Video: AVC (H.264), HEVC (H.265, including 10-bit HDR10 / HLG / HDR Vivid)
 * - Audio: AAC, MPEG (MP3)
 */
Mp4RemuxResult MuxDashFilesToMp4(
    const std::string& videoPath,
    const std::string& audioPath,
    const std::string& outputPath
);

} // namespace balabala_remux

#endif // BALABALA_MP4_REMUXER_H
