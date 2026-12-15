#include "video_color_enhancer.h"

#include <cstring>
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

const char* kFlatVertexShaderSrc = R"(
attribute vec2 aPos;
varying vec2 vUv;
void main() {
    // Map NDC (-1..1) to top-down buffer UV (u: 0..1 left-right, v: 0..1 top-bottom)
    vUv = vec2(aPos.x * 0.5 + 0.5, 0.5 - aPos.y * 0.5);
    gl_Position = vec4(aPos, 0.0, 1.0);
}
)";

const char* kFlatVividFragmentShaderSrc = R"(
#extension GL_OES_EGL_image_external : require
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

varying vec2 vUv;

uniform samplerExternalOES uTexture;
uniform mat4 uTexMatrix;

void main() {
    vec2 uv = (uTexMatrix * vec4(vUv, 0.0, 1.0)).xy;
    vec4 src = texture2D(uTexture, uv);
    vec3 c = clamp(src.rgb, 0.0, 1.0);

    // 1. Approximate Rec.709 / sRGB gamma decode into linear light
    vec3 lin = pow(max(c, vec3(0.0001)), vec3(2.2));
    float luma = dot(lin, vec3(0.2126, 0.7152, 0.0722));

    // 2. Perceptual dynamic range expansion (richer shadow depth + luminous highlight pop)
    float shadowCurve = mix(0.95, 1.06, smoothstep(0.02, 0.30, luma));
    float hiBoost = 1.0 + 0.14 * smoothstep(0.32, 0.88, luma) * (1.0 - 0.35 * smoothstep(0.82, 1.0, luma));
    float targetLuma = clamp(luma * shadowCurve * hiBoost, 0.0, 1.0);
    float lumaScale = (luma > 0.0005) ? (targetLuma / luma) : 1.0;
    lin = lin * clamp(lumaScale, 0.85, 1.24);

    // 3. Perceptual vibrance with warm skin-tone protection
    float maxC = max(lin.r, max(lin.g, lin.b));
    float minC = min(lin.r, min(lin.g, lin.b));
    float sat = (maxC > 0.0005) ? ((maxC - minC) / maxC) : 0.0;
    float warmRG = smoothstep(0.02, 0.25, lin.r - lin.g);
    float warmGB = smoothstep(0.01, 0.22, lin.g - lin.b);
    float skinWeight = warmRG * warmGB * (1.0 - smoothstep(0.55, 0.88, sat));
    float vibrance = mix(0.28, 0.10, skinWeight) * (1.0 - 0.52 * sat);
    float adjLuma = dot(lin, vec3(0.2126, 0.7152, 0.0722));
    vec3 vividLin = mix(vec3(adjLuma), lin, 1.0 + vibrance);

    // 4. Gentle wide-gamut expansion matrix + soft highlight shoulder
    vec3 gamutLin = vec3(
        1.06 * vividLin.r - 0.04 * vividLin.g - 0.02 * vividLin.b,
       -0.02 * vividLin.r + 1.05 * vividLin.g - 0.03 * vividLin.b,
       -0.02 * vividLin.r - 0.03 * vividLin.g + 1.05 * vividLin.b
    );
    gamutLin = max(gamutLin, vec3(0.0));
    vec3 softLin = gamutLin / (vec3(1.0) + max(gamutLin - vec3(0.92), vec3(0.0)) * 1.6);

    vec3 outRgb = pow(clamp(softLin, 0.0, 1.0), vec3(1.0 / 2.2));
    gl_FragColor = vec4(outRgb, 1.0);
}
)";

GLuint CompileShader(GLenum type, const char* src) {
    GLuint shader = glCreateShader(type);
    if (shader == 0) {
        return 0;
    }
    glShaderSource(shader, 1, &src, nullptr);
    glCompileShader(shader);
    GLint compiled = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &compiled);
    if (!compiled) {
        char logBuf[512] = {0};
        glGetShaderInfoLog(shader, sizeof(logBuf) - 1, nullptr, logBuf);
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "GL shader compile failed (type=%{public}u): %{public}s", type, logBuf);
        glDeleteShader(shader);
        return 0;
    }
    return shader;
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

// ===================== GlColorSession (Universal Vivid Shader) =====================

GlColorSession::GlColorSession(uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx)
    : displaySurfaceId_(displaySurfaceId),
      widthPx_(widthPx > 0 ? widthPx : 1080),
      heightPx_(heightPx > 0 ? heightPx : 608) {}

GlColorSession::~GlColorSession() {
    StopAndCleanup();
}

bool GlColorSession::Start(std::string& outVideoSurfaceId) {
    if (threadStarted_.exchange(true)) {
        return false;
    }
    renderThread_ = std::thread(&GlColorSession::RenderLoop, this);
    std::unique_lock<std::mutex> lk(mu_);
    initCv_.wait(lk, [this]() { return initDone_; });
    if (!initOk_) {
        lk.unlock();
        StopAndCleanup();
        return false;
    }
    outVideoSurfaceId = initVideoSurfaceId_;
    return true;
}

void GlColorSession::Resize(int32_t widthPx, int32_t heightPx) {
    if (widthPx <= 0 || heightPx <= 0) {
        return;
    }
    std::lock_guard<std::mutex> lk(mu_);
    if (stopRequested_) {
        return;
    }
    if (widthPx_ != widthPx || heightPx_ != heightPx) {
        widthPx_ = widthPx;
        heightPx_ = heightPx;
        resizePending_ = true;
        dirty_ = true;
        cv_.notify_one();
    }
}

void GlColorSession::SetPaused(bool paused) {
    std::lock_guard<std::mutex> lk(mu_);
    if (stopRequested_) {
        return;
    }
    paused_ = paused;
    if (!paused) {
        dirty_ = true;
    }
    cv_.notify_one();
}

bool GlColorSession::HasError() const {
    return hasError_.load();
}

void GlColorSession::StopAndCleanup() {
    {
        std::lock_guard<std::mutex> lk(mu_);
        stopRequested_ = true;
    }
    cv_.notify_all();
    if (renderThread_.joinable()) {
        renderThread_.join();
    }
}

void GlColorSession::OnFrameAvailableStatic(void* context) {
    auto* self = static_cast<GlColorSession*>(context);
    if (self != nullptr) {
        self->OnFrameAvailable();
    }
}

void GlColorSession::OnFrameAvailable() {
    std::lock_guard<std::mutex> lk(mu_);
    if (stopRequested_) {
        return;
    }
    frameAvailable_ = true;
    cv_.notify_one();
}

bool GlColorSession::CompileProgram() {
    GLuint vs = CompileShader(GL_VERTEX_SHADER, kFlatVertexShaderSrc);
    if (vs == 0) {
        return false;
    }
    GLuint fs = CompileShader(GL_FRAGMENT_SHADER, kFlatVividFragmentShaderSrc);
    if (fs == 0) {
        glDeleteShader(vs);
        return false;
    }
    program_ = glCreateProgram();
    if (program_ == 0) {
        glDeleteShader(vs);
        glDeleteShader(fs);
        return false;
    }
    glAttachShader(program_, vs);
    glAttachShader(program_, fs);
    glLinkProgram(program_);
    glDeleteShader(vs);
    glDeleteShader(fs);

    GLint linked = 0;
    glGetProgramiv(program_, GL_LINK_STATUS, &linked);
    if (!linked) {
        char logBuf[512] = {0};
        glGetProgramInfoLog(program_, sizeof(logBuf) - 1, nullptr, logBuf);
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "GL program link failed: %{public}s", logBuf);
        glDeleteProgram(program_);
        program_ = 0;
        return false;
    }

    locPos_ = glGetAttribLocation(program_, "aPos");
    locTex_ = glGetUniformLocation(program_, "uTexture");
    locTexMat_ = glGetUniformLocation(program_, "uTexMatrix");
    return locPos_ >= 0;
}

bool GlColorSession::InitEglAndGl(std::string& outVideoSurfaceId) {
    int32_t ret = OH_NativeWindow_CreateNativeWindowFromSurfaceId(displaySurfaceId_, &displayWindow_);
    if (ret != 0 || displayWindow_ == nullptr) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kColorLogDomain, kColorLogTag,
            "GL CreateNativeWindowFromSurfaceId failed ret=%{public}d", ret);
        return false;
    }

    OH_NativeWindow_NativeWindowHandleOpt(displayWindow_, SET_BUFFER_GEOMETRY, widthPx_, heightPx_);

    eglDisplay_ = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (eglDisplay_ == EGL_NO_DISPLAY) {
        return false;
    }
    EGLint major = 0;
    EGLint minor = 0;
    if (!eglInitialize(eglDisplay_, &major, &minor)) {
        return false;
    }

    const EGLint cfgAttribs[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_SURFACE_TYPE, EGL_WINDOW_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_NONE
    };
    EGLint numConfigs = 0;
    if (!eglChooseConfig(eglDisplay_, cfgAttribs, &eglConfig_, 1, &numConfigs) || numConfigs <= 0) {
        return false;
    }

    const EGLint ctxAttribs[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    eglContext_ = eglCreateContext(eglDisplay_, eglConfig_, EGL_NO_CONTEXT, ctxAttribs);
    if (eglContext_ == EGL_NO_CONTEXT) {
        return false;
    }

    eglSurface_ = eglCreateWindowSurface(
        eglDisplay_, eglConfig_, reinterpret_cast<EGLNativeWindowType>(displayWindow_), nullptr);
    if (eglSurface_ == EGL_NO_SURFACE) {
        return false;
    }

    if (!eglMakeCurrent(eglDisplay_, eglSurface_, eglSurface_, eglContext_)) {
        return false;
    }
    eglSwapInterval(eglDisplay_, 1);

    if (!CompileProgram()) {
        return false;
    }

    glGenTextures(1, &oesTexId_);
    if (oesTexId_ == 0) {
        return false;
    }
    glBindTexture(GL_TEXTURE_EXTERNAL_OES, oesTexId_);
    glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_EXTERNAL_OES, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glBindTexture(GL_TEXTURE_EXTERNAL_OES, 0);

    nativeImage_ = OH_NativeImage_Create(oesTexId_, GL_TEXTURE_EXTERNAL_OES);
    if (nativeImage_ == nullptr) {
        return false;
    }

    uint64_t videoSid = 0;
    ret = OH_NativeImage_GetSurfaceId(nativeImage_, &videoSid);
    if (ret != 0 || videoSid == 0) {
        return false;
    }

    OH_OnFrameAvailableListener listener;
    listener.context = this;
    listener.onFrameAvailable = &GlColorSession::OnFrameAvailableStatic;
    ret = OH_NativeImage_SetOnFrameAvailableListener(nativeImage_, listener);
    if (ret != 0) {
        return false;
    }

    outVideoSurfaceId = std::to_string(videoSid);
    OH_LOG_Print(LOG_APP, LOG_INFO, kColorLogDomain, kColorLogTag,
        "GL Vivid session ready displaySid=%{public}llu videoSid=%{public}s size=%{public}dx%{public}d",
        static_cast<unsigned long long>(displaySurfaceId_), outVideoSurfaceId.c_str(), widthPx_, heightPx_);
    return true;
}

void GlColorSession::CleanupEglAndGl() {
    if (nativeImage_ != nullptr) {
        OH_NativeImage_UnsetOnFrameAvailableListener(nativeImage_);
        OH_NativeImage_Destroy(&nativeImage_);
        nativeImage_ = nullptr;
    }
    if (eglDisplay_ != EGL_NO_DISPLAY && eglContext_ != EGL_NO_CONTEXT && eglSurface_ != EGL_NO_SURFACE) {
        eglMakeCurrent(eglDisplay_, eglSurface_, eglSurface_, eglContext_);
    }
    if (oesTexId_ != 0) {
        glDeleteTextures(1, &oesTexId_);
        oesTexId_ = 0;
    }
    if (program_ != 0) {
        glDeleteProgram(program_);
        program_ = 0;
    }
    if (eglDisplay_ != EGL_NO_DISPLAY) {
        eglMakeCurrent(eglDisplay_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (eglSurface_ != EGL_NO_SURFACE) {
            eglDestroySurface(eglDisplay_, eglSurface_);
            eglSurface_ = EGL_NO_SURFACE;
        }
        if (eglContext_ != EGL_NO_CONTEXT) {
            eglDestroyContext(eglDisplay_, eglContext_);
            eglContext_ = EGL_NO_CONTEXT;
        }
        eglDisplay_ = EGL_NO_DISPLAY;
    }
    if (displayWindow_ != nullptr) {
        OH_NativeWindow_DestroyNativeWindow(displayWindow_);
        displayWindow_ = nullptr;
    }
}

void GlColorSession::DrawFrame() {
    if (eglDisplay_ == EGL_NO_DISPLAY || eglSurface_ == EGL_NO_SURFACE || program_ == 0) {
        return;
    }

    int32_t reqW = 0;
    int32_t reqH = 0;
    bool doResize = false;
    {
        std::lock_guard<std::mutex> lk(mu_);
        reqW = widthPx_;
        reqH = heightPx_;
        doResize = resizePending_;
        resizePending_ = false;
    }

    if (doResize && displayWindow_ != nullptr && reqW > 0 && reqH > 0) {
        eglMakeCurrent(eglDisplay_, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        if (eglSurface_ != EGL_NO_SURFACE) {
            eglDestroySurface(eglDisplay_, eglSurface_);
            eglSurface_ = EGL_NO_SURFACE;
        }
        OH_NativeWindow_NativeWindowHandleOpt(displayWindow_, SET_BUFFER_GEOMETRY, reqW, reqH);
        eglSurface_ = eglCreateWindowSurface(
            eglDisplay_, eglConfig_, reinterpret_cast<EGLNativeWindowType>(displayWindow_), nullptr);
        if (eglSurface_ == EGL_NO_SURFACE ||
            !eglMakeCurrent(eglDisplay_, eglSurface_, eglSurface_, eglContext_)) {
            hasError_.store(true);
            return;
        }
        eglSwapInterval(eglDisplay_, 1);
    }

    EGLint surfW = 0;
    EGLint surfH = 0;
    eglQuerySurface(eglDisplay_, eglSurface_, EGL_WIDTH, &surfW);
    eglQuerySurface(eglDisplay_, eglSurface_, EGL_HEIGHT, &surfH);
    const int32_t vpW = (surfW > 0 && !doResize) ? surfW : (reqW > 0 ? reqW : surfW);
    const int32_t vpH = (surfH > 0 && !doResize) ? surfH : (reqH > 0 ? reqH : surfH);
    if (vpW <= 0 || vpH <= 0) {
        return;
    }

    glViewport(0, 0, vpW, vpH);
    glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
    glClear(GL_COLOR_BUFFER_BIT);

    if (!hasValidFrame_) {
        eglSwapBuffers(eglDisplay_, eglSurface_);
        return;
    }

    glUseProgram(program_);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_EXTERNAL_OES, oesTexId_);
    glUniform1i(locTex_, 0);
    glUniformMatrix4fv(locTexMat_, 1, GL_FALSE, texMatrix_);

    static const GLfloat kQuad[8] = {
        -1.0f, -1.0f,
         1.0f, -1.0f,
        -1.0f,  1.0f,
         1.0f,  1.0f
    };
    glEnableVertexAttribArray(static_cast<GLuint>(locPos_));
    glVertexAttribPointer(static_cast<GLuint>(locPos_), 2, GL_FLOAT, GL_FALSE, 0, kQuad);
    glDrawArrays(GL_TRIANGLE_STRIP, 0, 4);
    glDisableVertexAttribArray(static_cast<GLuint>(locPos_));
    glBindTexture(GL_TEXTURE_EXTERNAL_OES, 0);

    if (!eglSwapBuffers(eglDisplay_, eglSurface_)) {
        OH_LOG_Print(LOG_APP, LOG_WARN, kColorLogDomain, kColorLogTag,
            "GL eglSwapBuffers failed err=0x%{public}x", eglGetError());
    }
}

void GlColorSession::RenderLoop() {
    std::string videoSid;
    const bool ok = InitEglAndGl(videoSid);
    {
        std::lock_guard<std::mutex> lk(mu_);
        initOk_ = ok;
        initVideoSurfaceId_ = videoSid;
        initDone_ = true;
    }
    initCv_.notify_all();

    if (!ok) {
        hasError_.store(true);
        CleanupEglAndGl();
        return;
    }

    DrawFrame();

    while (true) {
        bool hasNewFrame = false;
        bool needDraw = false;
        {
            std::unique_lock<std::mutex> lk(mu_);
            cv_.wait(lk, [this]() {
                if (stopRequested_) {
                    return true;
                }
                if (paused_) {
                    return false;
                }
                return frameAvailable_ || dirty_ || resizePending_;
            });
            if (stopRequested_) {
                break;
            }
            hasNewFrame = frameAvailable_;
            frameAvailable_ = false;
            needDraw = hasNewFrame || dirty_ || resizePending_;
            dirty_ = false;
        }

        if (hasNewFrame && nativeImage_ != nullptr) {
            int32_t ret = OH_NativeImage_UpdateSurfaceImage(nativeImage_);
            if (ret == 0) {
                hasValidFrame_ = true;
                float mat[16];
                int32_t mRet = OH_NativeImage_GetBufferMatrix(nativeImage_, mat);
                if (mRet != 0) {
                    mRet = OH_NativeImage_GetTransformMatrixV2(nativeImage_, mat);
                }
                if (mRet == 0) {
                    std::memcpy(texMatrix_, mat, sizeof(texMatrix_));
                }
            }
        }

        if (needDraw) {
            DrawFrame();
        }
    }

    CleanupEglAndGl();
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
    if (displaySurfaceId == 0) {
        return 0;
    }
    std::shared_ptr<IColorSession> session;
    if (mode == kColorModeVpeBt2020) {
        session = std::make_shared<VpeColorSession>(displaySurfaceId, widthPx, heightPx);
    } else if (mode == kColorModeGlVivid) {
        session = std::make_shared<GlColorSession>(displaySurfaceId, widthPx, heightPx);
    } else {
        return 0;
    }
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
