#ifndef BALABALA_WSOLA_STRETCHER_H
#define BALABALA_WSOLA_STRETCHER_H

#include <cstdint>
#include <vector>

namespace balabala_pitch {

/**
 * High-fidelity stereo Waveform Similarity Overlap-Add (WSOLA) time-scale modifier.
 *
 * Strictly preserves original pitch (0.00 cents shift, zero resampling) across
 * 0.45x - 3.25x playback speeds for speech, singing, anime vocals, and polyphonic music.
 *
 * Uses a trapezoidal raised-cosine Hann overlap-add window with 2-stage coarse-to-fine
 * energy-normalized stereo cross-correlation (NCC), applying identical splice offsets to
 * both channels to preserve stereo imaging and inter-channel phase coherence.
 */
class WsolaStretcher {
public:
    WsolaStretcher();

    void Configure(int32_t sampleRate, int32_t channels);
    void Reset();
    void SetTempo(double tempo);
    double GetTempo() const { return tempo_; }

    /**
     * Resets input FIFO while seeding prevTail_ with an existing overlap continuation
     * tail so mid-stream tempo changes (re-stretched from raw PCM history in RAM)
     * crossfade C1-continuously with zero click or syllable repetition.
     */
    void PrimeFromOverlapTail(const int16_t* tailSamples, int32_t tailFrames, double initialNominalFrame);

    /**
     * Feeds interleaved S16LE PCM frames into the analysis buffer.
     * @param samples Interleaved int16_t PCM data (frameCount * channels samples).
     * @param frameCount Number of audio frames (samples per channel).
     * @param firstFramePtsUs Media timestamp (us) of frame 0 in this batch, or -1 if unknown.
     */
    void PushInput(const int16_t* samples, int32_t frameCount, int64_t firstFramePtsUs = -1);

    /**
     * Runs WSOLA synthesis while sufficient input frames are buffered, appending
     * time-stretched S16LE interleaved output frames to outSamples.
     * @param outSamples Destination vector (appended).
     * @param outEndMediaUs Optional output: estimated source media timestamp (us)
     *                      corresponding to the end of the newly appended output.
     * @return Number of output frames appended.
     */
    int32_t Process(std::vector<int16_t>& outSamples, int64_t* outEndMediaUs = nullptr);

    /**
     * Flushes remaining buffered input at end-of-stream.
     */
    int32_t Flush(std::vector<int16_t>& outSamples, int64_t* outEndMediaUs = nullptr);

    int32_t SampleRate() const { return sampleRate_; }
    int32_t Channels() const { return channels_; }
    int32_t OverlapFrames() const { return overlapFrames_; }
    int32_t SeekRadiusFrames() const { return seekRadiusFrames_; }
    int32_t BufferedInputFrames() const;
    int64_t CurrentMediaPtsUs() const;

private:
    int32_t FindBestOffset(int32_t idealFramePos, int32_t availableFrames) const;
    double ComputeStereoNcc(int32_t candFramePos, int32_t stride) const;
    void CompactInputBuffer(int32_t dropFrames);
    void RebuildWindowTables();

    int32_t sampleRate_ = 48000;
    int32_t channels_ = 2;
    double tempo_ = 1.0;
    bool passthroughAligned_ = false;

    int32_t overlapFrames_ = 576;     // ~12 ms raised-cosine crossfade
    int32_t hopFrames_ = 1152;        // ~24 ms synthesis hop (12 ms fade + 12 ms pure PCM)
    int32_t seekRadiusFrames_ = 672;  // +/- 14 ms correlation search window (~71 Hz fundamental)

    std::vector<float> fadeIn_;
    std::vector<float> fadeOut_;

    // Interleaved S16LE input FIFO and reference continuation tail
    std::vector<int16_t> inputBuf_;
    std::vector<int16_t> prevTail_;
    bool hasPrevTail_ = false;

    // Fractional analysis cursor relative to frame 0 of inputBuf_
    double nominalInputFrame_ = 0.0;

    // Source timeline tracking (microseconds, double precision avoids rounding drift)
    bool hasPtsAnchor_ = false;
    double inputHeadPtsUs_ = 0.0;
    int64_t totalInputFramesFed_ = 0;
    int64_t totalInputFramesDropped_ = 0;
};

} // namespace balabala_pitch

#endif // BALABALA_WSOLA_STRETCHER_H
