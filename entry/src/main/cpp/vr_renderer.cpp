#include "vr_renderer.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <hilog/log.h>

namespace balabala_vr {

namespace {

constexpr unsigned int kVrLogDomain = 0xD00B;
constexpr const char* kVrLogTag = "VrRender";
constexpr float kDegToRad = 3.14159265358979323846f / 180.0f;

const char* kVertexShaderSrc = R"(
attribute vec2 aPos;
varying vec2 vNdc;
void main() {
    vNdc = aPos;
    gl_Position = vec4(aPos, 0.0, 1.0);
}
)";

const char* kFragmentShaderSrc = R"(
#extension GL_OES_EGL_image_external : require
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

varying vec2 vNdc;

uniform samplerExternalOES uTexture;
uniform mat4 uTexMatrix;
uniform mat3 uCamRot;
uniform float uAspect;
uniform float uFovRad;
uniform int uProjMode;
uniform float uMirrored;

const float PI = 3.14159265359;
const float TWO_PI = 6.28318530718;

vec4 sampleEquirect(vec3 dir) {
    vec3 d = normalize(dir);
    float lon = atan(d.x, -d.z);
    float lat = asin(clamp(d.y, -1.0, 1.0));
    float u = 0.5 + lon / TWO_PI;
    if (uMirrored > 0.5) {
        u = 1.0 - u;
    }
    // OH_NativeImage's buffer transform matrix maps top-down (v=0 top, v=1 bottom) to texture space
    float v = 0.5 - lat / PI;
    vec2 uv = (uTexMatrix * vec4(u, v, 0.0, 1.0)).xy;
    return texture2D(uTexture, uv);
}

void main() {
    if (uProjMode == 1) {
        // Little Planet (stereographic projection)
        float safeAspect = max(uAspect, 0.2);
        float sqrtA = sqrt(safeAspect);
        float zoom = tan(clamp(uFovRad, 0.55, 2.2) * 0.5) * 1.45;
        vec2 p = vec2(vNdc.x * sqrtA, vNdc.y / sqrtA) * zoom;
        float r2 = dot(p, p);
        vec3 localDir = vec3(2.0 * p.x, r2 - 1.0, 2.0 * p.y) / (r2 + 1.0);
        vec3 worldDir = uCamRot * localDir;
        gl_FragColor = sampleEquirect(worldDir);
        return;
    }

    vec2 ndc = vNdc;
    float effAspect = max(uAspect, 0.2);
    float vignette = 1.0;

    if (uProjMode == 2) {
        // Dual-eye Cardboard VR split-screen mode
        if (abs(ndc.x) < 0.004) {
            gl_FragColor = vec4(0.0, 0.0, 0.0, 1.0);
            return;
        }
        float eyeX = ndc.x < 0.0 ? (ndc.x * 2.0 + 1.0) : (ndc.x * 2.0 - 1.0);
        ndc = vec2(eyeX, ndc.y);
        effAspect = max(uAspect * 0.5, 0.2);
        float r2 = dot(ndc, ndc);
        if (r2 > 1.38) {
            gl_FragColor = vec4(0.0, 0.0, 0.0, 1.0);
            return;
        }
        ndc *= (1.0 + 0.14 * r2);
        vignette = smoothstep(1.38, 1.08, r2);
    }

    float halfTan = tan(clamp(uFovRad, 0.45, 2.15) * 0.5);
    float sqrtA = sqrt(effAspect);
    vec3 localRay = normalize(vec3(
        ndc.x * halfTan * sqrtA,
        ndc.y * halfTan / sqrtA,
        -1.0
    ));
    vec3 worldDir = uCamRot * localRay;
    vec4 col = sampleEquirect(worldDir);
    gl_FragColor = vec4(col.rgb * vignette, 1.0);
}
)";

// Column-major 3x3 matrix multiplication: out = a * b
void MulMat3(const float a[9], const float b[9], float out[9]) {
    for (int col = 0; col < 3; ++col) {
        for (int row = 0; row < 3; ++row) {
            out[col * 3 + row] =
                a[0 * 3 + row] * b[col * 3 + 0] +
                a[1 * 3 + row] * b[col * 3 + 1] +
                a[2 * 3 + row] * b[col * 3 + 2];
        }
    }
}

void BuildCameraRotMat3(float yawDeg, float pitchDeg, float rollDeg, float out[9]) {
    const float yaw = yawDeg * kDegToRad;
    const float pitch = std::max(-89.0f, std::min(89.0f, pitchDeg)) * kDegToRad;
    const float roll = rollDeg * kDegToRad;

    const float cy = std::cos(yaw);
    const float sy = std::sin(yaw);
    const float cp = std::cos(pitch);
    const float sp = std::sin(pitch);
    const float cr = std::cos(roll);
    const float sr = std::sin(roll);

    // Column-major matrices: m[col*3 + row]
    // R_yaw: maps (0,0,-1) -> (+sy, 0, -cy)
    const float rYaw[9] = {
         cy, 0.0f,  sy,
        0.0f, 1.0f, 0.0f,
        -sy, 0.0f,  cy
    };
    // R_pitch: maps (0,0,-1) -> (0, +sp, -cp)
    const float rPitch[9] = {
        1.0f, 0.0f, 0.0f,
        0.0f,  cp,   sp,
        0.0f, -sp,   cp
    };
    // R_roll: rotates around Z
    const float rRoll[9] = {
         cr,  sr, 0.0f,
        -sr,  cr, 0.0f,
        0.0f, 0.0f, 1.0f
    };

    float tmp[9];
    MulMat3(rYaw, rPitch, tmp);
    MulMat3(tmp, rRoll, out);
}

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
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "Shader compile failed (type=%{public}u): %{public}s",
            type, logBuf);
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

} // namespace

VrSession::VrSession(uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx)
    : displaySurfaceId_(displaySurfaceId),
      widthPx_(widthPx > 0 ? widthPx : 1080),
      heightPx_(heightPx > 0 ? heightPx : 608) {}

VrSession::~VrSession() {
    StopAndJoin();
}

bool VrSession::Start(std::string& outVideoSurfaceId) {
    if (threadStarted_.exchange(true)) {
        return false;
    }
    renderThread_ = std::thread(&VrSession::RenderLoop, this);
    std::unique_lock<std::mutex> lk(mu_);
    initCv_.wait(lk, [this]() { return initDone_; });
    if (!initOk_) {
        lk.unlock();
        StopAndJoin();
        return false;
    }
    outVideoSurfaceId = initVideoSurfaceId_;
    return true;
}

void VrSession::Resize(int32_t widthPx, int32_t heightPx) {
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
        cameraDirty_ = true;
        cv_.notify_one();
    }
}

void VrSession::SetCamera(const VrCameraState& cam) {
    std::lock_guard<std::mutex> lk(mu_);
    if (stopRequested_) {
        return;
    }
    camera_ = cam;
    cameraDirty_ = true;
    cv_.notify_one();
}

void VrSession::SetPaused(bool paused) {
    std::lock_guard<std::mutex> lk(mu_);
    if (stopRequested_) {
        return;
    }
    paused_ = paused;
    if (!paused) {
        cameraDirty_ = true;
    }
    cv_.notify_one();
}

void VrSession::StopAndJoin() {
    {
        std::lock_guard<std::mutex> lk(mu_);
        stopRequested_ = true;
    }
    cv_.notify_all();
    if (renderThread_.joinable()) {
        renderThread_.join();
    }
}

void VrSession::OnFrameAvailableStatic(void* context) {
    auto* self = static_cast<VrSession*>(context);
    if (self != nullptr) {
        self->OnFrameAvailable();
    }
}

void VrSession::OnFrameAvailable() {
    std::lock_guard<std::mutex> lk(mu_);
    if (stopRequested_) {
        return;
    }
    frameAvailable_ = true;
    cv_.notify_one();
}

bool VrSession::CompileProgram() {
    GLuint vs = CompileShader(GL_VERTEX_SHADER, kVertexShaderSrc);
    if (vs == 0) {
        return false;
    }
    GLuint fs = CompileShader(GL_FRAGMENT_SHADER, kFragmentShaderSrc);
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
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "Program link failed: %{public}s", logBuf);
        glDeleteProgram(program_);
        program_ = 0;
        return false;
    }

    locPos_ = glGetAttribLocation(program_, "aPos");
    locTex_ = glGetUniformLocation(program_, "uTexture");
    locTexMat_ = glGetUniformLocation(program_, "uTexMatrix");
    locCamRot_ = glGetUniformLocation(program_, "uCamRot");
    locAspect_ = glGetUniformLocation(program_, "uAspect");
    locFovRad_ = glGetUniformLocation(program_, "uFovRad");
    locProjMode_ = glGetUniformLocation(program_, "uProjMode");
    locMirrored_ = glGetUniformLocation(program_, "uMirrored");
    return locPos_ >= 0;
}

bool VrSession::InitEglAndGl(std::string& outVideoSurfaceId) {
    int32_t ret = OH_NativeWindow_CreateNativeWindowFromSurfaceId(displaySurfaceId_, &displayWindow_);
    if (ret != 0 || displayWindow_ == nullptr) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag,
            "CreateNativeWindowFromSurfaceId failed ret=%{public}d sid=%{public}llu",
            ret, static_cast<unsigned long long>(displaySurfaceId_));
        return false;
    }

    OH_NativeWindow_NativeWindowHandleOpt(displayWindow_, SET_BUFFER_GEOMETRY, widthPx_, heightPx_);

    eglDisplay_ = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (eglDisplay_ == EGL_NO_DISPLAY) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "eglGetDisplay failed");
        return false;
    }
    EGLint major = 0;
    EGLint minor = 0;
    if (!eglInitialize(eglDisplay_, &major, &minor)) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "eglInitialize failed err=0x%{public}x", eglGetError());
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
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "eglChooseConfig failed err=0x%{public}x", eglGetError());
        return false;
    }

    const EGLint ctxAttribs[] = {EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE};
    eglContext_ = eglCreateContext(eglDisplay_, eglConfig_, EGL_NO_CONTEXT, ctxAttribs);
    if (eglContext_ == EGL_NO_CONTEXT) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "eglCreateContext failed err=0x%{public}x", eglGetError());
        return false;
    }

    eglSurface_ = eglCreateWindowSurface(
        eglDisplay_, eglConfig_, reinterpret_cast<EGLNativeWindowType>(displayWindow_), nullptr);
    if (eglSurface_ == EGL_NO_SURFACE) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag,
            "eglCreateWindowSurface failed err=0x%{public}x", eglGetError());
        return false;
    }

    if (!eglMakeCurrent(eglDisplay_, eglSurface_, eglSurface_, eglContext_)) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "eglMakeCurrent failed err=0x%{public}x", eglGetError());
        return false;
    }
    eglSwapInterval(eglDisplay_, 1);

    if (!CompileProgram()) {
        return false;
    }

    glGenTextures(1, &oesTexId_);
    if (oesTexId_ == 0) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "glGenTextures failed");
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
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "OH_NativeImage_Create failed");
        return false;
    }

    uint64_t videoSid = 0;
    ret = OH_NativeImage_GetSurfaceId(nativeImage_, &videoSid);
    if (ret != 0 || videoSid == 0) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag, "OH_NativeImage_GetSurfaceId failed ret=%{public}d", ret);
        return false;
    }

    OH_OnFrameAvailableListener listener;
    listener.context = this;
    listener.onFrameAvailable = &VrSession::OnFrameAvailableStatic;
    ret = OH_NativeImage_SetOnFrameAvailableListener(nativeImage_, listener);
    if (ret != 0) {
        OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag,
            "OH_NativeImage_SetOnFrameAvailableListener failed ret=%{public}d", ret);
        return false;
    }

    outVideoSurfaceId = std::to_string(videoSid);
    OH_LOG_Print(LOG_APP, LOG_INFO, kVrLogDomain, kVrLogTag,
        "VR session ready displaySid=%{public}llu videoSid=%{public}s size=%{public}dx%{public}d",
        static_cast<unsigned long long>(displaySurfaceId_), outVideoSurfaceId.c_str(), widthPx_, heightPx_);
    return true;
}

void VrSession::CleanupEglAndGl() {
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
        // Do NOT call eglTerminate: EGL_DEFAULT_DISPLAY is shared across sessions in the process.
        eglDisplay_ = EGL_NO_DISPLAY;
    }
    if (displayWindow_ != nullptr) {
        OH_NativeWindow_DestroyNativeWindow(displayWindow_);
        displayWindow_ = nullptr;
    }
}

void VrSession::DrawFrame() {
    if (eglDisplay_ == EGL_NO_DISPLAY || eglSurface_ == EGL_NO_SURFACE || program_ == 0) {
        return;
    }

    VrCameraState cam;
    int32_t reqW = 0;
    int32_t reqH = 0;
    bool doResize = false;
    {
        std::lock_guard<std::mutex> lk(mu_);
        cam = camera_;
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
            OH_LOG_Print(LOG_APP, LOG_ERROR, kVrLogDomain, kVrLogTag,
                "Recreate EGLSurface on resize %{public}dx%{public}d failed err=0x%{public}x",
                reqW, reqH, eglGetError());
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

    float camRot[9];
    BuildCameraRotMat3(cam.yawDeg, cam.pitchDeg, cam.rollDeg, camRot);
    glUniformMatrix3fv(locCamRot_, 1, GL_FALSE, camRot);
    glUniform1f(locAspect_, static_cast<float>(vpW) / static_cast<float>(vpH));
    glUniform1f(locFovRad_, cam.fovDeg * kDegToRad);
    glUniform1i(locProjMode_, cam.projectionMode);
    glUniform1f(locMirrored_, cam.mirrored ? 1.0f : 0.0f);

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
        OH_LOG_Print(LOG_APP, LOG_WARN, kVrLogDomain, kVrLogTag, "eglSwapBuffers failed err=0x%{public}x", eglGetError());
    }
}

void VrSession::RenderLoop() {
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
        CleanupEglAndGl();
        return;
    }

    // Present an initial clean black frame so the Surface has valid content immediately.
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
                return frameAvailable_ || cameraDirty_ || resizePending_;
            });
            if (stopRequested_) {
                break;
            }
            hasNewFrame = frameAvailable_;
            frameAvailable_ = false;
            needDraw = hasNewFrame || cameraDirty_ || resizePending_;
            cameraDirty_ = false;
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
                    if (!loggedFirstMatrix_) {
                        loggedFirstMatrix_ = true;
                        OH_LOG_Print(LOG_APP, LOG_INFO, kVrLogDomain, kVrLogTag,
                            "First frame texMatrix: [%{public}.2f,%{public}.2f,%{public}.2f,%{public}.2f | %{public}.2f,%{public}.2f,%{public}.2f,%{public}.2f]",
                            texMatrix_[0], texMatrix_[1], texMatrix_[4], texMatrix_[5],
                            texMatrix_[12], texMatrix_[13], texMatrix_[10], texMatrix_[15]);
                    }
                }
            }
        }

        if (needDraw) {
            DrawFrame();
        }
    }

    CleanupEglAndGl();
}

VrSessionManager& VrSessionManager::Instance() {
    static VrSessionManager mgr;
    return mgr;
}

int32_t VrSessionManager::CreateSession(
    uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx, std::string& outVideoSurfaceId) {
    if (displaySurfaceId == 0) {
        return 0;
    }
    auto session = std::make_shared<VrSession>(displaySurfaceId, widthPx, heightPx);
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

std::shared_ptr<VrSession> VrSessionManager::Find(int32_t sessionId) {
    std::lock_guard<std::mutex> lk(mapMu_);
    auto it = sessions_.find(sessionId);
    if (it == sessions_.end()) {
        return nullptr;
    }
    return it->second;
}

void VrSessionManager::ResizeSession(int32_t sessionId, int32_t widthPx, int32_t heightPx) {
    auto s = Find(sessionId);
    if (s) {
        s->Resize(widthPx, heightPx);
    }
}

void VrSessionManager::SetCamera(int32_t sessionId, const VrCameraState& cam) {
    auto s = Find(sessionId);
    if (s) {
        s->SetCamera(cam);
    }
}

void VrSessionManager::SetPaused(int32_t sessionId, bool paused) {
    auto s = Find(sessionId);
    if (s) {
        s->SetPaused(paused);
    }
}

void VrSessionManager::DestroySession(int32_t sessionId) {
    std::shared_ptr<VrSession> target;
    {
        std::lock_guard<std::mutex> lk(mapMu_);
        auto it = sessions_.find(sessionId);
        if (it != sessions_.end()) {
            target = std::move(it->second);
            sessions_.erase(it);
        }
    }
    if (target) {
        target->StopAndJoin();
    }
}

} // namespace balabala_vr
