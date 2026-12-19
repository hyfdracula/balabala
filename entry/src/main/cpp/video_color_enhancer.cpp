#include "video_color_enhancer.h"

#include <hilog/log.h>

namespace balabala_color {

namespace {

constexpr unsigned int kColorLogDomain = 0xD00B;
constexpr const char* kColorLogTag = "VideoColor";

std::once_flag g_vpeInitOnce;
std::mutex g_vpeSupportMu;
bool g_vpeSupportChecked = false;
bool g_vpeSdr2HdrSupported = false;
OH_NativeBuffer_Format g_vpeOutPixelFormat = NATIVEBUFFER_PIXEL_FMT_YCBCR_P010;

void EnsureVpeEnvInitialized() {
    std::call_once(g_vpeInitOnce, []() {
        VideoProcessing_ErrorCode ret = OH_VideoProcessing_InitializeEnvironment();
        OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
            "VPE InitializeEnvironment ret=%{public}d", static_cast<int32_t>(ret));
    });
}

bool QueryVpeSdr2HdrFormat(OH_NativeBuffer_Format& outFmt) {
    std::lock_guard<std::mutex> lk(g_vpeSupportMu);
    if (g_vpeSupportChecked) {
        outFmt = g_vpeOutPixelFormat;
        return g_vpeSdr2HdrSupported;
    }
    EnsureVpeEnvInitialized();
    const OH_NativeBuffer_Format inCandidates[] = {
        NATIVEBUFFER_PIXEL_FMT_YCBCR_420_SP,
        NATIVEBUFFER_PIXEL_FMT_RGBA_8888
    };
    const OH_NativeBuffer_Format outCandidates[] = {
        NATIVEBUFFER_PIXEL_FMT_YCBCR_P010,
        NATIVEBUFFER_PIXEL_FMT_YCRCB_P010,
        NATIVEBUFFER_PIXEL_FMT_RGBA_1010102
    };
    bool found = false;
    OH_NativeBuffer_Format picked = NATIVEBUFFER_PIXEL_FMT_YCBCR_P010;
    for (OH_NativeBuffer_Format inFmt : inCandidates) {
        for (OH_NativeBuffer_Format candOut : outCandidates) {
            VideoProcessing_ColorSpaceInfo inInfo{};
            inInfo.metadataType = OH_VIDEO_NONE;
            inInfo.colorSpace = OH_COLORSPACE_BT709_LIMIT;
            inInfo.pixelFormat = inFmt;

            VideoProcessing_ColorSpaceInfo outInfo{};
            outInfo.metadataType = OH_VIDEO_HDR_HLG;
            outInfo.colorSpace = OH_COLORSPACE_BT2020_HLG_LIMIT;
            outInfo.pixelFormat = candOut;

            if (OH_VideoProcessing_IsColorSpaceConversionSupported(&inInfo, &outInfo)) {
                found = true;
                picked = candOut;
                break;
            }
        }
        if (found) {
            break;
        }
    }
    g_vpeSupportChecked = true;
    g_vpeSdr2HdrSupported = found;
    g_vpeOutPixelFormat = picked;
    outFmt = picked;
    OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
        "VPE SDR2HDR BT709->BT2020_HLG supported=%{public}d outFmt=%{public}d",
        found ? 1 : 0, static_cast<int32_t>(picked));
    return found;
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
    OH_NativeBuffer_Format outFmt = NATIVEBUFFER_PIXEL_FMT_YCBCR_P010;
    if (!QueryVpeSdr2HdrFormat(outFmt)) {
        return false;
    }

    int32_t wRet = OH_NativeWindow_CreateNativeWindowFromSurfaceId(displaySurfaceId_, &outWindow_);
    if (wRet != 0 || outWindow_ == nullptr) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "VPE CreateNativeWindowFromSurfaceId failed ret=%{public}d", wRet);
        return false;
    }

    uint8_t metadataType = static_cast<uint8_t>(OH_VIDEO_HDR_HLG);
    int32_t metaRet = OH_NativeWindow_SetMetadataValue(
        outWindow_, OH_HDR_METADATA_TYPE, sizeof(uint8_t), &metadataType);
    int32_t fmtRet = OH_NativeWindow_NativeWindowHandleOpt(outWindow_, SET_FORMAT, outFmt);
    int32_t csRet = OH_NativeWindow_SetColorSpace(outWindow_, OH_COLORSPACE_BT2020_HLG_LIMIT);
    if (metaRet != 0 || fmtRet != 0 || csRet != 0) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "VPE configure outWindow failed meta=%{public}d fmt=%{public}d cs=%{public}d",
            metaRet, fmtRet, csRet);
        OH_NativeWindow_DestroyNativeWindow(outWindow_);
        outWindow_ = nullptr;
        return false;
    }

    VideoProcessing_ErrorCode ret = OH_VideoProcessing_Create(
        &processor_, VIDEO_PROCESSING_TYPE_COLOR_SPACE_CONVERSION);
    if (ret != VIDEO_PROCESSING_SUCCESS || processor_ == nullptr) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "OH_VideoProcessing_Create failed ret=%{public}d", static_cast<int32_t>(ret));
        OH_NativeWindow_DestroyNativeWindow(outWindow_);
        outWindow_ = nullptr;
        return false;
    }

    ret = OH_VideoProcessingCallback_Create(&callback_);
    if (ret == VIDEO_PROCESSING_SUCCESS && callback_ != nullptr) {
        OH_VideoProcessingCallback_BindOnError(callback_, &VpeColorSession::OnErrorStatic);
        OH_VideoProcessingCallback_BindOnState(callback_, &VpeColorSession::OnStateStatic);
        // Intentionally do NOT bind OnNewOutputBuffer so VPE directly outputs converted buffers to outWindow_.
        OH_VideoProcessing_RegisterCallback(processor_, callback_, this);
    }

    uint64_t inSid = 0;

    ret = OH_VideoProcessing_GetSurface(processor_, &inWindow_);
    if (ret != VIDEO_PROCESSING_SUCCESS || inWindow_ == nullptr) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "OH_VideoProcessing_GetSurface failed ret=%{public}d", static_cast<int32_t>(ret));
        goto fail;
    }

    if (OH_NativeWindow_GetSurfaceId(inWindow_, &inSid) != 0 || inSid == 0) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "OH_NativeWindow_GetSurfaceId failed");
        goto fail;
    }

    ret = OH_VideoProcessing_SetSurface(processor_, outWindow_);
    if (ret != VIDEO_PROCESSING_SUCCESS) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "OH_VideoProcessing_SetSurface failed ret=%{public}d", static_cast<int32_t>(ret));
        goto fail;
    }

    ret = OH_VideoProcessing_Start(processor_);
    if (ret != VIDEO_PROCESSING_SUCCESS) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "OH_VideoProcessing_Start failed ret=%{public}d", static_cast<int32_t>(ret));
        goto fail;
    }

    started_ = true;
    outVideoSurfaceId = std::to_string(inSid);
    OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
        "VPE SDR2HDR session started displaySid=%{public}llu videoSid=%{public}s",
        static_cast<unsigned long long>(displaySurfaceId_), outVideoSurfaceId.c_str());
    return true;

fail:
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

void VpeColorSession::StopAndCleanup() {
    std::lock_guard<std::mutex> lk(mu_);
    if (cleaned_) {
        return;
    }
    cleaned_ = true;
    if (processor_ != nullptr) {
        if (started_) {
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

bool ColorSessionManager::IsVpeSdr2HdrSupported() {
    OH_NativeBuffer_Format unused = NATIVEBUFFER_PIXEL_FMT_YCBCR_P010;
    return QueryVpeSdr2HdrFormat(unused);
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
