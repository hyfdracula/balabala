#include "wsola_stretcher.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace balabala_pitch {

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kMinTempo = 0.45;
constexpr double kMaxTempo = 3.25;
constexpr double kMinRefEnergy = 1.0e-3;

inline int16_t ClampS16(float v) {
    if (v >= 32767.0f) {
        return 32767;
    }
    if (v <= -32768.0f) {
        return -32768;
    }
    return static_cast<int16_t>(std::lrintf(v));
}

} // namespace

WsolaStretcher::WsolaStretcher() {
    Configure(48000, 2);
}

void WsolaStretcher::Configure(int32_t sampleRate, int32_t channels) {
    sampleRate_ = std::max(8000, std::min(192000, sampleRate > 0 ? sampleRate : 48000));
    channels_ = (channels == 1) ? 1 : 2;

    // 12 ms raised-cosine Hann crossfade + 12 ms unmodified flat body = 24 ms synthesis hop,
    // +/- 14 ms correlation search radius (covers vocal & instrument pitches down to ~71 Hz).
    overlapFrames_ = std::max(64, (sampleRate_ * 12) / 1000);
    hopFrames_ = std::max(overlapFrames_ * 2, (sampleRate_ * 24) / 1000);
    seekRadiusFrames_ = std::max(64, (sampleRate_ * 14) / 1000);

    RebuildWindowTables();
    Reset();
}

void WsolaStretcher::RebuildWindowTables() {
    fadeIn_.resize(static_cast<size_t>(overlapFrames_));
    fadeOut_.resize(static_cast<size_t>(overlapFrames_));
    const double denom = static_cast<double>(overlapFrames_);
    for (int32_t i = 0; i < overlapFrames_; ++i) {
        // Symmetric raised-cosine Hann ramp: fadeIn[i] + fadeOut[i] == 1.0 identically
        const double phase = kPi * (static_cast<double>(i) + 0.5) / denom;
        const float wIn = static_cast<float>(0.5 * (1.0 - std::cos(phase)));
        fadeIn_[static_cast<size_t>(i)] = wIn;
        fadeOut_[static_cast<size_t>(i)] = 1.0f - wIn;
    }
}

void WsolaStretcher::Reset() {
    inputBuf_.clear();
    prevTail_.clear();
    hasPrevTail_ = false;
    passthroughAligned_ = false;
    nominalInputFrame_ = 0.0;
    hasPtsAnchor_ = false;
    inputHeadPtsUs_ = 0.0;
    totalInputFramesFed_ = 0;
    totalInputFramesDropped_ = 0;
}

void WsolaStretcher::PrimeFromOverlapTail(
    const int16_t* tailSamples,
    int32_t tailFrames,
    double initialNominalFrame
) {
    inputBuf_.clear();
    hasPtsAnchor_ = false;
    inputHeadPtsUs_ = 0.0;
    totalInputFramesFed_ = 0;
    totalInputFramesDropped_ = 0;
    passthroughAligned_ = false;
    nominalInputFrame_ = std::max(0.0, initialNominalFrame);

    if (tailSamples != nullptr && tailFrames >= overlapFrames_ && overlapFrames_ > 0 && channels_ > 0) {
        const size_t ovSamples = static_cast<size_t>(overlapFrames_) * static_cast<size_t>(channels_);
        prevTail_.assign(tailSamples, tailSamples + ovSamples);
        hasPrevTail_ = true;
    } else {
        prevTail_.clear();
        hasPrevTail_ = false;
    }
}

void WsolaStretcher::SetTempo(double tempo) {
    if (!std::isfinite(tempo) || tempo <= 0.0) {
        tempo_ = 1.0;
        return;
    }
    const double clamped = std::max(kMinTempo, std::min(kMaxTempo, tempo));
    if (std::fabs(clamped - 1.0) > 1.0e-4) {
        passthroughAligned_ = false;
    }
    tempo_ = clamped;
}

int32_t WsolaStretcher::BufferedInputFrames() const {
    if (channels_ <= 0) {
        return 0;
    }
    return static_cast<int32_t>(inputBuf_.size() / static_cast<size_t>(channels_));
}

int64_t WsolaStretcher::CurrentMediaPtsUs() const {
    if (!hasPtsAnchor_ || sampleRate_ <= 0) {
        return 0;
    }
    const double deltaUs = (nominalInputFrame_ * 1000000.0) / static_cast<double>(sampleRate_);
    const double pts = inputHeadPtsUs_ + deltaUs;
    return pts > 0.0 ? static_cast<int64_t>(std::llround(pts)) : 0;
}

void WsolaStretcher::PushInput(const int16_t* samples, int32_t frameCount, int64_t firstFramePtsUs) {
    if (samples == nullptr || frameCount <= 0 || channels_ <= 0) {
        return;
    }
    const int32_t existingFrames = BufferedInputFrames();
    if (firstFramePtsUs >= 0) {
        const double existingUs = (static_cast<double>(existingFrames) * 1000000.0) / static_cast<double>(sampleRate_);
        if (!hasPtsAnchor_) {
            inputHeadPtsUs_ = std::max(0.0, static_cast<double>(firstFramePtsUs) - existingUs);
            hasPtsAnchor_ = true;
        } else {
            // Re-anchor smoothly if decoder PTS jumps (e.g. priming gap / edit list)
            const double predictedUs = inputHeadPtsUs_ + existingUs;
            if (std::fabs(static_cast<double>(firstFramePtsUs) - predictedUs) > 40000.0) {
                inputHeadPtsUs_ = std::max(0.0, static_cast<double>(firstFramePtsUs) - existingUs);
            }
        }
    }

    const size_t sampleCount = static_cast<size_t>(frameCount) * static_cast<size_t>(channels_);
    inputBuf_.insert(inputBuf_.end(), samples, samples + sampleCount);
    totalInputFramesFed_ += frameCount;
}

void WsolaStretcher::CompactInputBuffer(int32_t dropFrames) {
    if (dropFrames <= 0) {
        return;
    }
    const int32_t avail = BufferedInputFrames();
    const int32_t actualDrop = std::min(dropFrames, avail);
    if (actualDrop <= 0) {
        return;
    }
    const size_t dropSamples = static_cast<size_t>(actualDrop) * static_cast<size_t>(channels_);
    inputBuf_.erase(inputBuf_.begin(), inputBuf_.begin() + static_cast<std::ptrdiff_t>(dropSamples));
    nominalInputFrame_ -= static_cast<double>(actualDrop);
    totalInputFramesDropped_ += actualDrop;
    if (hasPtsAnchor_ && sampleRate_ > 0) {
        inputHeadPtsUs_ += (static_cast<double>(actualDrop) * 1000000.0) / static_cast<double>(sampleRate_);
    }
}

double WsolaStretcher::ComputeStereoNcc(int32_t candFramePos, int32_t stride) const {
    const int16_t* ref = prevTail_.data();
    const int16_t* cand = inputBuf_.data() + static_cast<size_t>(candFramePos) * static_cast<size_t>(channels_);

    double cross = 0.0;
    double eRef = 0.0;
    double eCand = 0.0;

    if (channels_ == 2) {
        for (int32_t i = 0; i < overlapFrames_; i += stride) {
            const size_t idx = static_cast<size_t>(i) * 2U;
            const double rl = static_cast<double>(ref[idx]);
            const double rr = static_cast<double>(ref[idx + 1U]);
            const double cl = static_cast<double>(cand[idx]);
            const double cr = static_cast<double>(cand[idx + 1U]);
            cross += rl * cl + rr * cr;
            eRef += rl * rl + rr * rr;
            eCand += cl * cl + cr * cr;
        }
    } else {
        for (int32_t i = 0; i < overlapFrames_; i += stride) {
            const double r = static_cast<double>(ref[i]);
            const double c = static_cast<double>(cand[i]);
            cross += r * c;
            eRef += r * r;
            eCand += c * c;
        }
    }

    if (eRef < kMinRefEnergy || eCand < kMinRefEnergy) {
        return 0.0;
    }
    return cross / (std::sqrt(eRef * eCand) + 1.0e-6);
}

int32_t WsolaStretcher::FindBestOffset(int32_t idealFramePos, int32_t availableFrames) const {
    const int32_t grainLen = hopFrames_ + overlapFrames_;
    const int32_t minPos = std::max(0, idealFramePos - seekRadiusFrames_);
    const int32_t maxPos = std::min(availableFrames - grainLen, idealFramePos + seekRadiusFrames_);
    if (minPos >= maxPos) {
        return std::max(0, std::min(availableFrames - grainLen, idealFramePos));
    }

    // Check reference tail energy first; during silence avoid hunting noise floor
    double refEnergy = 0.0;
    const int32_t checkStride = 4;
    for (int32_t i = 0; i < overlapFrames_; i += checkStride) {
        const size_t idx = static_cast<size_t>(i) * static_cast<size_t>(channels_);
        const double s0 = static_cast<double>(prevTail_[idx]);
        refEnergy += s0 * s0;
        if (channels_ == 2) {
            const double s1 = static_cast<double>(prevTail_[idx + 1U]);
            refEnergy += s1 * s1;
        }
    }
    if (refEnergy < 1024.0) {
        return std::max(minPos, std::min(maxPos, idealFramePos));
    }

    // Stage 1: Coarse search (step 4 frames, decimated correlation stride 4)
    constexpr int32_t kCoarseStep = 4;
    int32_t bestCoarsePos = std::max(minPos, std::min(maxPos, idealFramePos));
    double bestScore = -2.0;
    for (int32_t pos = minPos; pos <= maxPos; pos += kCoarseStep) {
        const double score = ComputeStereoNcc(pos, 4);
        if (score > bestScore) {
            bestScore = score;
            bestCoarsePos = pos;
        }
    }

    // Stage 2: Full-resolution fine refinement around bestCoarsePos
    const int32_t fineMin = std::max(minPos, bestCoarsePos - kCoarseStep);
    const int32_t fineMax = std::min(maxPos, bestCoarsePos + kCoarseStep);
    int32_t bestFinePos = bestCoarsePos;
    double bestFineScore = -2.0;
    for (int32_t pos = fineMin; pos <= fineMax; ++pos) {
        const double score = ComputeStereoNcc(pos, 1);
        if (score > bestFineScore) {
            bestFineScore = score;
            bestFinePos = pos;
        }
    }
    return bestFinePos;
}

int32_t WsolaStretcher::Process(std::vector<int16_t>& outSamples, int64_t* outEndMediaUs) {
    const int32_t grainLen = hopFrames_ + overlapFrames_;
    const bool isUnityTempo = std::fabs(tempo_ - 1.0) <= 1.0e-4;
    int32_t totalOutFrames = 0;

    while (true) {
        const int32_t availFrames = BufferedInputFrames();

        if (!hasPrevTail_) {
            const int32_t startPos = std::max(0, static_cast<int32_t>(std::llround(nominalInputFrame_)));
            if (availFrames < startPos + grainLen) {
                break;
            }
            const size_t startSamples = static_cast<size_t>(startPos) * static_cast<size_t>(channels_);
            const size_t hopSamples = static_cast<size_t>(hopFrames_) * static_cast<size_t>(channels_);
            const size_t ovSamples = static_cast<size_t>(overlapFrames_) * static_cast<size_t>(channels_);
            outSamples.insert(
                outSamples.end(),
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(startSamples),
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(startSamples + hopSamples)
            );
            prevTail_.assign(
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(startSamples + hopSamples),
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(startSamples + hopSamples + ovSamples)
            );
            hasPrevTail_ = true;
            if (isUnityTempo) {
                nominalInputFrame_ = static_cast<double>(startPos + hopFrames_);
                passthroughAligned_ = true;
            } else {
                nominalInputFrame_ = static_cast<double>(startPos) + static_cast<double>(hopFrames_) * tempo_;
                passthroughAligned_ = false;
            }
            totalOutFrames += hopFrames_;

            const int32_t drop = static_cast<int32_t>(std::floor(nominalInputFrame_)) - seekRadiusFrames_;
            if (drop > 0) {
                CompactInputBuffer(drop);
            }
            continue;
        }

        const int32_t idealPos = static_cast<int32_t>(std::llround(nominalInputFrame_));

        // Bit-exact zero-CPU 1.0x passthrough once aligned with the natural raw PCM stream
        if (isUnityTempo && passthroughAligned_) {
            if (idealPos < 0 || availFrames < idealPos + grainLen) {
                break;
            }
            const size_t baseSamples = static_cast<size_t>(idealPos) * static_cast<size_t>(channels_);
            const size_t hopSamples = static_cast<size_t>(hopFrames_) * static_cast<size_t>(channels_);
            const size_t ovSamples = static_cast<size_t>(overlapFrames_) * static_cast<size_t>(channels_);
            outSamples.insert(
                outSamples.end(),
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(baseSamples),
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(baseSamples + hopSamples)
            );
            prevTail_.assign(
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(baseSamples + hopSamples),
                inputBuf_.begin() + static_cast<std::ptrdiff_t>(baseSamples + hopSamples + ovSamples)
            );
            nominalInputFrame_ = static_cast<double>(idealPos + hopFrames_);
            totalOutFrames += hopFrames_;

            const int32_t drop = static_cast<int32_t>(std::floor(nominalInputFrame_)) - seekRadiusFrames_;
            if (drop > 0) {
                CompactInputBuffer(drop);
            }
            continue;
        }
        const int32_t neededEnd = idealPos + seekRadiusFrames_ + grainLen;
        if (availFrames < neededEnd) {
            break;
        }

        const int32_t bestPos = FindBestOffset(idealPos, availFrames);
        const size_t outBase = outSamples.size();
        const size_t hopSamples = static_cast<size_t>(hopFrames_) * static_cast<size_t>(channels_);
        outSamples.resize(outBase + hopSamples);

        const int16_t* candBase = inputBuf_.data() + static_cast<size_t>(bestPos) * static_cast<size_t>(channels_);
        int16_t* dst = outSamples.data() + outBase;

        // 1. Raised-cosine crossfade over [0 .. overlapFrames_ - 1]
        if (channels_ == 2) {
            for (int32_t i = 0; i < overlapFrames_; ++i) {
                const float wIn = fadeIn_[static_cast<size_t>(i)];
                const float wOut = fadeOut_[static_cast<size_t>(i)];
                const size_t idx = static_cast<size_t>(i) * 2U;
                dst[idx] = ClampS16(static_cast<float>(prevTail_[idx]) * wOut + static_cast<float>(candBase[idx]) * wIn);
                dst[idx + 1U] = ClampS16(static_cast<float>(prevTail_[idx + 1U]) * wOut + static_cast<float>(candBase[idx + 1U]) * wIn);
            }
        } else {
            for (int32_t i = 0; i < overlapFrames_; ++i) {
                const float wIn = fadeIn_[static_cast<size_t>(i)];
                const float wOut = fadeOut_[static_cast<size_t>(i)];
                dst[i] = ClampS16(static_cast<float>(prevTail_[i]) * wOut + static_cast<float>(candBase[i]) * wIn);
            }
        }

        // 2. Unmodified original PCM body over [overlapFrames_ .. hopFrames_ - 1]
        const int32_t bodyFrames = hopFrames_ - overlapFrames_;
        if (bodyFrames > 0) {
            const size_t ovSamples = static_cast<size_t>(overlapFrames_) * static_cast<size_t>(channels_);
            const size_t bodySamples = static_cast<size_t>(bodyFrames) * static_cast<size_t>(channels_);
            std::memcpy(dst + ovSamples, candBase + ovSamples, bodySamples * sizeof(int16_t));
        }

        // 3. Capture natural continuation tail [hopFrames_ .. hopFrames_ + overlapFrames_ - 1]
        const size_t ovSamples = static_cast<size_t>(overlapFrames_) * static_cast<size_t>(channels_);
        prevTail_.assign(candBase + hopSamples, candBase + hopSamples + ovSamples);

        // 4. Advance analysis cursor; when entering 1.0x snap directly to bestPos + hopFrames_ for bit-exact passthrough
        if (isUnityTempo) {
            nominalInputFrame_ = static_cast<double>(bestPos + hopFrames_);
            passthroughAligned_ = true;
        } else {
            nominalInputFrame_ += static_cast<double>(hopFrames_) * tempo_;
            passthroughAligned_ = false;
        }
        totalOutFrames += hopFrames_;

        const int32_t drop = static_cast<int32_t>(std::floor(nominalInputFrame_)) - seekRadiusFrames_;
        if (drop > 0) {
            CompactInputBuffer(drop);
        }
    }

    if (outEndMediaUs != nullptr) {
        *outEndMediaUs = CurrentMediaPtsUs();
    }
    return totalOutFrames;
}

int32_t WsolaStretcher::Flush(std::vector<int16_t>& outSamples, int64_t* outEndMediaUs) {
    int32_t produced = Process(outSamples, outEndMediaUs);
    if (hasPrevTail_ && !prevTail_.empty()) {
        // Fade out remaining tail cleanly to zero so EOS never pops
        const size_t outBase = outSamples.size();
        const size_t ovSamples = prevTail_.size();
        outSamples.resize(outBase + ovSamples);
        int16_t* dst = outSamples.data() + outBase;
        if (channels_ == 2) {
            for (int32_t i = 0; i < overlapFrames_; ++i) {
                const float wOut = fadeOut_[static_cast<size_t>(i)];
                const size_t idx = static_cast<size_t>(i) * 2U;
                dst[idx] = ClampS16(static_cast<float>(prevTail_[idx]) * wOut);
                dst[idx + 1U] = ClampS16(static_cast<float>(prevTail_[idx + 1U]) * wOut);
            }
        } else {
            for (int32_t i = 0; i < overlapFrames_; ++i) {
                const float wOut = fadeOut_[static_cast<size_t>(i)];
                dst[i] = ClampS16(static_cast<float>(prevTail_[i]) * wOut);
            }
        }
        produced += overlapFrames_;
        prevTail_.clear();
        hasPrevTail_ = false;
    }
    inputBuf_.clear();
    if (outEndMediaUs != nullptr) {
        *outEndMediaUs = CurrentMediaPtsUs();
    }
    return produced;
}

} // namespace balabala_pitch
