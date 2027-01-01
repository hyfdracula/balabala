#include "video_color_enhancer.h"

#include <algorithm>
#include <hilog/log.h>
#include <vector>

namespace balabala_color {

namespace {

constexpr unsigned int kColorLogDomain = 0xD00B;
constexpr const char* kColorLogTag = "VideoColor";

struct VpeSdr2HdrProfile {
    bool supported = false;
    VpeProbeInfo probeInfo{};
    OH_NativeBuffer_ColorSpace inColorSpace = OH_COLORSPACE_BT709_LIMIT;
    OH_NativeBuffer_ColorSpace outColorSpace = OH_COLORSPACE_BT2020_HLG_LIMIT;
    OH_NativeBuffer_MetadataType outMetadataType = OH_VIDEO_HDR_HLG;
    std::vector<OH_NativeBuffer_Format> outFormats;
};

std::mutex g_vpeSupportMu;
bool g_vpeEnvInitialized = false;
bool g_vpeSupportChecked = false;
VpeSdr2HdrProfile g_vpeProfile{};
// A successful Start does not guarantee the first decoded buffer will be accepted.
// This is only a session-order hint. Never blacklist a format for other streams.
std::atomic<int32_t> g_lastRejectedCompatFormat{-1};

bool EnsureVpeEnvInitializedLocked() {
    if (g_vpeEnvInitialized) {
        return true;
    }
    VideoProcessing_ErrorCode ret = OH_VideoProcessing_InitializeEnvironment();
    OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
        "VPE InitializeEnvironment ret=%{public}d", static_cast<int32_t>(ret));
    if (ret == VIDEO_PROCESSING_SUCCESS || ret == VIDEO_PROCESSING_ERROR_OPERATION_NOT_PERMITTED) {
        g_vpeEnvInitialized = true;
        return true;
    }
    return false;
}

bool QueryBaseVpeCscSupported() {
    struct BaselinePair {
        OH_NativeBuffer_MetadataType inMeta;
        OH_NativeBuffer_ColorSpace inCs;
        OH_NativeBuffer_Format inFmt;
        OH_NativeBuffer_MetadataType outMeta;
        OH_NativeBuffer_ColorSpace outCs;
        OH_NativeBuffer_Format outFmt;
    };
    // Guaranteed baseline VPE CSC conversions registered in HarmonyOS VPE CAPI capability table
    // whenever vendor libvideoprocessingengine_ext.z.so is present (HDR2HDR / HDR2SDR / SDR2SDR).
    const BaselinePair baselines[] = {
        {
            OH_VIDEO_HDR_HDR10, OH_COLORSPACE_BT2020_PQ_LIMIT, NATIVEBUFFER_PIXEL_FMT_YCBCR_P010,
            OH_VIDEO_HDR_HLG, OH_COLORSPACE_BT2020_HLG_LIMIT, NATIVEBUFFER_PIXEL_FMT_YCBCR_P010
        },
        {
            OH_VIDEO_HDR_VIVID, OH_COLORSPACE_BT2020_HLG_LIMIT, NATIVEBUFFER_PIXEL_FMT_YCBCR_P010,
            OH_VIDEO_NONE, OH_COLORSPACE_BT709_LIMIT, NATIVEBUFFER_PIXEL_FMT_YCBCR_420_SP
        },
        {
            OH_VIDEO_NONE, OH_COLORSPACE_BT601_EBU_LIMIT, NATIVEBUFFER_PIXEL_FMT_YCBCR_420_SP,
            OH_VIDEO_NONE, OH_COLORSPACE_BT709_LIMIT, NATIVEBUFFER_PIXEL_FMT_YCBCR_420_SP
        }
    };
    for (const BaselinePair& b : baselines) {
        VideoProcessing_ColorSpaceInfo inInfo{};
        inInfo.metadataType = b.inMeta;
        inInfo.colorSpace = b.inCs;
        inInfo.pixelFormat = b.inFmt;

        VideoProcessing_ColorSpaceInfo outInfo{};
        outInfo.metadataType = b.outMeta;
        outInfo.colorSpace = b.outCs;
        outInfo.pixelFormat = b.outFmt;

        if (OH_VideoProcessing_IsColorSpaceConversionSupported(&inInfo, &outInfo)) {
            return true;
        }
    }
    return false;
}

bool ProbeVpeCscInstanceCreation() {
    OH_VideoProcessing* probeProc = nullptr;
    VideoProcessing_ErrorCode ret = OH_VideoProcessing_Create(
        &probeProc, VIDEO_PROCESSING_TYPE_COLOR_SPACE_CONVERSION);
    if (ret == VIDEO_PROCESSING_SUCCESS && probeProc != nullptr) {
        OH_VideoProcessing_Destroy(probeProc);
        return true;
    }
    if (probeProc != nullptr) {
        OH_VideoProcessing_Destroy(probeProc);
    }
    OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
        "VPE CSC create probe failed ret=%{public}d", static_cast<int32_t>(ret));
    return false;
}

bool QueryVpeSdr2HdrProfile(VpeSdr2HdrProfile& outProfile, bool forceRefresh = false) {
    std::lock_guard<std::mutex> lk(g_vpeSupportMu);
    if (g_vpeSupportChecked && !forceRefresh) {
        if (!g_vpeEnvInitialized) {
            (void)EnsureVpeEnvInitializedLocked();
        }
        outProfile = g_vpeProfile;
        return g_vpeProfile.supported;
    }
    const bool envOk = EnsureVpeEnvInitializedLocked();
    struct CandidatePair {
        OH_NativeBuffer_ColorSpace inCs;
        OH_NativeBuffer_ColorSpace outCs;
        OH_NativeBuffer_MetadataType outMeta;
    };
    const CandidatePair pairCandidates[] = {
        { OH_COLORSPACE_BT709_LIMIT, OH_COLORSPACE_BT2020_HLG_LIMIT, OH_VIDEO_HDR_HLG },
        { OH_COLORSPACE_BT709_LIMIT, OH_COLORSPACE_BT2020_HLG_LIMIT, OH_VIDEO_HDR_VIVID },
        { OH_COLORSPACE_BT709_LIMIT, OH_COLORSPACE_BT2020_PQ_LIMIT, OH_VIDEO_HDR_HDR10 },
        { OH_COLORSPACE_BT709_LIMIT, OH_COLORSPACE_BT2020_PQ_LIMIT, OH_VIDEO_HDR_VIVID },
        { OH_COLORSPACE_BT709_FULL, OH_COLORSPACE_BT2020_HLG_LIMIT, OH_VIDEO_HDR_HLG },
        { OH_COLORSPACE_BT709_FULL, OH_COLORSPACE_BT2020_HLG_FULL, OH_VIDEO_HDR_HLG }
    };
    const OH_NativeBuffer_Format inCandidates[] = {
        NATIVEBUFFER_PIXEL_FMT_YCBCR_420_SP,
        NATIVEBUFFER_PIXEL_FMT_YCRCB_420_SP,
        NATIVEBUFFER_PIXEL_FMT_RGBA_8888
    };
    const OH_NativeBuffer_Format outCandidates[] = {
        NATIVEBUFFER_PIXEL_FMT_YCBCR_P010,
        NATIVEBUFFER_PIXEL_FMT_YCRCB_P010,
        NATIVEBUFFER_PIXEL_FMT_RGBA_1010102
    };

    VpeSdr2HdrProfile matched{};
    matched.probeInfo.envOk = envOk;
    for (const CandidatePair& pair : pairCandidates) {
        std::vector<OH_NativeBuffer_Format> supportedOuts;
        for (OH_NativeBuffer_Format candOut : outCandidates) {
            bool outOk = false;
            for (OH_NativeBuffer_Format inFmt : inCandidates) {
                VideoProcessing_ColorSpaceInfo inInfo{};
                inInfo.metadataType = OH_VIDEO_NONE;
                inInfo.colorSpace = pair.inCs;
                inInfo.pixelFormat = inFmt;

                VideoProcessing_ColorSpaceInfo outInfo{};
                outInfo.metadataType = pair.outMeta;
                outInfo.colorSpace = pair.outCs;
                outInfo.pixelFormat = candOut;

                if (OH_VideoProcessing_IsColorSpaceConversionSupported(&inInfo, &outInfo)) {
                    outOk = true;
                    break;
                }
            }
            if (outOk) {
                supportedOuts.push_back(candOut);
            }
        }
        if (!supportedOuts.empty()) {
            matched.supported = true;
            matched.probeInfo.tier = kVpeProbeTierExactSdr2Hdr;
            matched.probeInfo.exactSdr2Hdr = true;
            matched.probeInfo.baseCscSupported = true;
            matched.probeInfo.cscCreateOk = true;
            matched.inColorSpace = pair.inCs;
            matched.outColorSpace = pair.outCs;
            matched.outMetadataType = pair.outMeta;
            matched.outFormats = std::move(supportedOuts);
            break;
        }
    }

    // HarmonyOS / OpenHarmony video_processing_capi_capability.cpp checks static SDR2SDR/HDR2SDR/HDR2HDR
    // lookup sets and omits SDR2HDR entries even when vendor libvideoprocessingengine_ext.z.so supports
    // API 22+ SDR2HDR at runtime (ColorSpaceConverterVideoNative bypasses the CAPI static table and queries
    // ExtensionManager directly). Verify live VPE CSC vendor extension + instance creation as Tier-1 fallback.
    if (!matched.supported) {
        const bool baseCsc = QueryBaseVpeCscSupported();
        const bool createOk = baseCsc ? ProbeVpeCscInstanceCreation() : false;
        matched.probeInfo.baseCscSupported = baseCsc;
        matched.probeInfo.cscCreateOk = createOk;
        if (baseCsc && createOk) {
            matched.supported = true;
            matched.probeInfo.tier = kVpeProbeTierEngineFallback;
            matched.inColorSpace = OH_COLORSPACE_BT709_LIMIT;
            matched.outColorSpace = OH_COLORSPACE_BT2020_HLG_LIMIT;
            matched.outMetadataType = OH_VIDEO_HDR_HLG;
            matched.outFormats = {
                NATIVEBUFFER_PIXEL_FMT_YCBCR_P010,
                NATIVEBUFFER_PIXEL_FMT_YCRCB_P010,
                NATIVEBUFFER_PIXEL_FMT_RGBA_1010102
            };
        }
    }

    if (envOk || matched.supported) {
        g_vpeSupportChecked = true;
        g_vpeProfile = matched;
    }
    outProfile = matched;
    const int32_t firstFmt = matched.outFormats.empty()
        ? static_cast<int32_t>(NATIVEBUFFER_PIXEL_FMT_YCBCR_P010)
        : static_cast<int32_t>(matched.outFormats[0]);
    OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
        "VPE SDR2HDR probe envOk=%{public}d tier=%{public}d supported=%{public}d exact=%{public}d baseCsc=%{public}d createOk=%{public}d inCs=%{public}d outCs=%{public}d outMeta=%{public}d fmtCnt=%{public}zu firstFmt=%{public}d",
        envOk ? 1 : 0,
        matched.probeInfo.tier,
        matched.supported ? 1 : 0,
        matched.probeInfo.exactSdr2Hdr ? 1 : 0,
        matched.probeInfo.baseCscSupported ? 1 : 0,
        matched.probeInfo.cscCreateOk ? 1 : 0,
        static_cast<int32_t>(matched.inColorSpace),
        static_cast<int32_t>(matched.outColorSpace),
        static_cast<int32_t>(matched.outMetadataType),
        matched.outFormats.size(),
        firstFmt);
    return matched.supported;
}

} // namespace

// ===================== VpeColorSession (SDR -> BT.2020 HLG) =====================

VpeColorSession::VpeColorSession(uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx)
    : displaySurfaceId_(displaySurfaceId),
      widthPx_(widthPx > 0 ? widthPx : 1080),
      heightPx_(heightPx > 0 ? heightPx : 608) {}

VpeColorSession::~VpeColorSession() {
    StopAndCleanup();
}

void VpeColorSession::OnErrorStatic(
    OH_VideoProcessing* /*processor*/, VideoProcessing_ErrorCode error, void* userData) {
    auto* self = static_cast<VpeColorSession*>(userData);
    if (self != nullptr) {
        self->lastError_.store(static_cast<int32_t>(error));
        self->hasError_.store(true);
    }
    OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
        "VPE runtime OnError code=%{public}d", static_cast<int32_t>(error));
}

void VpeColorSession::OnStateStatic(
    OH_VideoProcessing* /*processor*/, VideoProcessing_State state, void* /*userData*/) {
    OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
        "VPE state=%{public}d", static_cast<int32_t>(state));
}

bool VpeColorSession::Start(std::string& outVideoSurfaceId) {
    std::lock_guard<std::mutex> lk(mu_);
    VpeSdr2HdrProfile profile{};
    if (!QueryVpeSdr2HdrProfile(profile, false) || profile.outFormats.empty()) {
        return false;
    }

    const bool compat = profile.probeInfo.tier == kVpeProbeTierEngineFallback;
    if (compat) {
        const int32_t rejected = g_lastRejectedCompatFormat.load();
        auto it = std::find(profile.outFormats.begin(), profile.outFormats.end(), rejected);
        if (it != profile.outFormats.end()) {
            std::rotate(profile.outFormats.begin(), it + 1, profile.outFormats.end());
        }
    }
    for (OH_NativeBuffer_Format outFmt : profile.outFormats) {
        lastError_.store(0);
        hasError_.store(false);
        int32_t wRet = OH_NativeWindow_CreateNativeWindowFromSurfaceId(displaySurfaceId_, &outWindow_);
        if (wRet != 0 || outWindow_ == nullptr) {
            OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
                "VPE CreateNativeWindowFromSurfaceId failed ret=%{public}d", wRet);
            return false;
        }

        uint8_t metadataType = static_cast<uint8_t>(profile.outMetadataType);
        int32_t metaRet = OH_NativeWindow_SetMetadataValue(
            outWindow_, OH_HDR_METADATA_TYPE, sizeof(uint8_t), &metadataType);
        int32_t fmtRet = OH_NativeWindow_NativeWindowHandleOpt(outWindow_, SET_FORMAT, outFmt);
        int32_t csRet = OH_NativeWindow_SetColorSpace(outWindow_, profile.outColorSpace);
        if (metaRet != 0 || fmtRet != 0 || csRet != 0) {
            OH_LOG_Print(LOG_APP, LOG_WARN, kColorLogDomain, kColorLogTag,
                "VPE configure outWindow failed fmt=%{public}d meta=%{public}d fmtRet=%{public}d csRet=%{public}d",
                static_cast<int32_t>(outFmt), metaRet, fmtRet, csRet);
            OH_NativeWindow_DestroyNativeWindow(outWindow_);
            outWindow_ = nullptr;
            continue;
        }

        VideoProcessing_ErrorCode ret = OH_VideoProcessing_Create(
            &processor_, VIDEO_PROCESSING_TYPE_COLOR_SPACE_CONVERSION);
        if (ret != VIDEO_PROCESSING_SUCCESS || processor_ == nullptr) {
            OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
                "OH_VideoProcessing_Create failed ret=%{public}d", static_cast<int32_t>(ret));
            if (processor_ != nullptr) {
                OH_VideoProcessing_Destroy(processor_);
                processor_ = nullptr;
            }
            OH_NativeWindow_DestroyNativeWindow(outWindow_);
            outWindow_ = nullptr;
            return false;
        }

        ret = OH_VideoProcessingCallback_Create(&callback_);
        bool attemptOk = ret == VIDEO_PROCESSING_SUCCESS && callback_ != nullptr;
        if (attemptOk) {
            ret = OH_VideoProcessingCallback_BindOnError(callback_, &VpeColorSession::OnErrorStatic);
            attemptOk = ret == VIDEO_PROCESSING_SUCCESS;
        }
        if (attemptOk) {
            OH_VideoProcessingCallback_BindOnState(callback_, &VpeColorSession::OnStateStatic);
            // No output callback: the processor renders directly to outWindow_.
            ret = OH_VideoProcessing_RegisterCallback(processor_, callback_, this);
            attemptOk = ret == VIDEO_PROCESSING_SUCCESS;
        }
        if (!attemptOk) {
            OH_LOG_Print(LOG_APP, LOG_WARN, kColorLogDomain, kColorLogTag,
                "VPE error callback unavailable ret=%{public}d", static_cast<int32_t>(ret));
        }

        uint64_t inSid = 0;
        if (attemptOk) {
            ret = OH_VideoProcessing_GetSurface(processor_, &inWindow_);
            if (ret != VIDEO_PROCESSING_SUCCESS || inWindow_ == nullptr) {
                OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
                    "OH_VideoProcessing_GetSurface failed ret=%{public}d", static_cast<int32_t>(ret));
                attemptOk = false;
            }
        }

        if (attemptOk) {
            // Best-effort default SDR colorspace + metadata on input surface for live/VOD streams missing VUI tags.
            uint8_t inMetaNone = static_cast<uint8_t>(OH_VIDEO_NONE);
            (void)OH_NativeWindow_SetMetadataValue(inWindow_, OH_HDR_METADATA_TYPE, sizeof(uint8_t), &inMetaNone);
            (void)OH_NativeWindow_SetColorSpace(inWindow_, profile.inColorSpace);
            if (OH_NativeWindow_GetSurfaceId(inWindow_, &inSid) != 0 || inSid == 0) {
                OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
                    "OH_NativeWindow_GetSurfaceId failed");
                attemptOk = false;
            }
        }

        if (attemptOk) {
            ret = OH_VideoProcessing_SetSurface(processor_, outWindow_);
            if (ret != VIDEO_PROCESSING_SUCCESS) {
                OH_LOG_Print(LOG_APP, LOG_WARN, kColorLogDomain, kColorLogTag,
                    "OH_VideoProcessing_SetSurface failed fmt=%{public}d ret=%{public}d",
                    static_cast<int32_t>(outFmt), static_cast<int32_t>(ret));
                attemptOk = false;
            }
        }

        if (attemptOk) {
            ret = OH_VideoProcessing_Start(processor_);
            if (ret != VIDEO_PROCESSING_SUCCESS) {
                OH_LOG_Print(LOG_APP, LOG_WARN, kColorLogDomain, kColorLogTag,
                    "OH_VideoProcessing_Start failed fmt=%{public}d ret=%{public}d",
                    static_cast<int32_t>(outFmt), static_cast<int32_t>(ret));
                attemptOk = false;
            }
        }

        if (attemptOk) {
            started_ = true;
            compatFormat_ = compat ? static_cast<int32_t>(outFmt) : -1;
            outVideoSurfaceId = std::to_string(inSid);
            OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
                "VPE SDR2HDR session started fmt=%{public}d displaySid=%{public}llu videoSid=%{public}s",
                static_cast<int32_t>(outFmt),
                static_cast<unsigned long long>(displaySurfaceId_),
                outVideoSurfaceId.c_str());
            return true;
        }

        if (processor_ != nullptr) {
            OH_VideoProcessing_Destroy(processor_);
            processor_ = nullptr;
        }
        if (callback_ != nullptr) {
            OH_VideoProcessingCallback_Destroy(callback_);
            callback_ = nullptr;
        }
        if (inWindow_ != nullptr) {
            OH_NativeWindow_DestroyNativeWindow(inWindow_);
            inWindow_ = nullptr;
        }
        if (outWindow_ != nullptr) {
            OH_NativeWindow_DestroyNativeWindow(outWindow_);
            outWindow_ = nullptr;
        }
    }
    return false;
}

void VpeColorSession::Resize(int32_t widthPx, int32_t heightPx) {
    if (widthPx > 0 && heightPx > 0) {
        std::lock_guard<std::mutex> lk(mu_);
        widthPx_ = widthPx;
        heightPx_ = heightPx;
    }
}

void VpeColorSession::SetPaused(bool /*paused*/) {
    // VPE runs event-driven on incoming decoder buffers; idle automatically when AVPlayer pauses.
}

bool VpeColorSession::HasError() const {
    return hasError_.load();
}

int32_t VpeColorSession::LastError() const {
    return lastError_.load();
}

void VpeColorSession::StopAndCleanup() {
    std::lock_guard<std::mutex> lk(mu_);
    if (cleaned_) {
        return;
    }
    cleaned_ = true;
    if (processor_ != nullptr) {
        if (started_) {
            if (compatFormat_ >= 0 && lastError_.load() == VIDEO_PROCESSING_ERROR_INVALID_VALUE) {
                g_lastRejectedCompatFormat.store(compatFormat_);
            }
            OH_VideoProcessing_Stop(processor_);
            started_ = false;
        }
        OH_VideoProcessing_Destroy(processor_);
        processor_ = nullptr;
    }
    if (callback_ != nullptr) {
        OH_VideoProcessingCallback_Destroy(callback_);
        callback_ = nullptr;
    }
    if (inWindow_ != nullptr) {
        OH_NativeWindow_DestroyNativeWindow(inWindow_);
        inWindow_ = nullptr;
    }
    if (outWindow_ != nullptr) {
        OH_NativeWindow_DestroyNativeWindow(outWindow_);
        outWindow_ = nullptr;
    }
}

// ===================== ColorSessionManager =====================

ColorSessionManager& ColorSessionManager::Instance() {
    static ColorSessionManager mgr;
    return mgr;
}

bool ColorSessionManager::IsVpeSdr2HdrSupported(bool forceRefresh) {
    VpeSdr2HdrProfile unused{};
    return QueryVpeSdr2HdrProfile(unused, forceRefresh);
}

VpeProbeInfo ColorSessionManager::GetVpeSdr2HdrProbeInfo(bool forceRefresh) {
    VpeSdr2HdrProfile profile{};
    (void)QueryVpeSdr2HdrProfile(profile, forceRefresh);
    return profile.probeInfo;
}

int32_t ColorSessionManager::CreateSession(
    uint64_t displaySurfaceId,
    int32_t widthPx,
    int32_t heightPx,
    int32_t mode,
    std::string& outVideoSurfaceId
) {
    if (displaySurfaceId == 0 || mode != kColorModeVpeBt2020) {
        return 0;
    }
    std::shared_ptr<IColorSession> session = std::make_shared<VpeColorSession>(displaySurfaceId, widthPx, heightPx);
    if (!session->Start(outVideoSurfaceId)) {
        return 0;
    }
    std::lock_guard<std::mutex> lk(mapMu_);
    int32_t id = nextId_++;
    if (nextId_ <= 0) {
        nextId_ = 1;
    }
    sessions_[id] = std::move(session);
    return id;
}

std::shared_ptr<IColorSession> ColorSessionManager::Find(int32_t sessionId) {
    std::lock_guard<std::mutex> lk(mapMu_);
    auto it = sessions_.find(sessionId);
    if (it == sessions_.end()) {
        return nullptr;
    }
    return it->second;
}

void ColorSessionManager::ResizeSession(int32_t sessionId, int32_t widthPx, int32_t heightPx) {
    auto s = Find(sessionId);
    if (s) {
        s->Resize(widthPx, heightPx);
    }
}

void ColorSessionManager::SetPaused(int32_t sessionId, bool paused) {
    auto s = Find(sessionId);
    if (s) {
        s->SetPaused(paused);
    }
}

bool ColorSessionManager::HasError(int32_t sessionId) {
    auto s = Find(sessionId);
    return s ? s->HasError() : false;
}

int32_t ColorSessionManager::LastError(int32_t sessionId) {
    auto s = Find(sessionId);
    return s ? s->LastError() : 0;
}

void ColorSessionManager::DestroySession(int32_t sessionId) {
    std::shared_ptr<IColorSession> target;
    {
        std::lock_guard<std::mutex> lk(mapMu_);
        auto it = sessions_.find(sessionId);
        if (it != sessions_.end()) {
            target = std::move(it->second);
            sessions_.erase(it);
        }
    }
    if (target) {
        target->StopAndCleanup();
    }
}

} // namespace balabala_color
