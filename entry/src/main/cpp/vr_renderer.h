#ifndef BALABALA_VR_RENDERER_H
#define BALABALA_VR_RENDERER_H

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <unordered_map>

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>
#include <native_image/native_image.h>
#include <native_window/external_window.h>

namespace balabala_vr {

struct VrCameraState {
    float yawDeg = 0.0f;
    float pitchDeg = 0.0f;
    float rollDeg = 0.0f;
    float fovDeg = 80.0f;
    int32_t projectionMode = 0; // 0 = 360 sphere, 1 = little planet, 2 = cardboard dual-eye
    bool mirrored = false;
};

class VrSession {
public:
    VrSession(uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx);
    ~VrSession();

    bool Start(std::string& outVideoSurfaceId);
    void Resize(int32_t widthPx, int32_t heightPx);
    void SetCamera(const VrCameraState& cam);
    void SetPaused(bool paused);
    void StopAndJoin();

private:
    static void OnFrameAvailableStatic(void* context);
    void OnFrameAvailable();
    void RenderLoop();
    bool InitEglAndGl(std::string& outVideoSurfaceId);
    void CleanupEglAndGl();
    bool CompileProgram();
    void DrawFrame();

    uint64_t displaySurfaceId_ = 0;
    int32_t widthPx_ = 1;
    int32_t heightPx_ = 1;

    std::mutex mu_;
    std::condition_variable cv_;
    std::condition_variable initCv_;
    bool initDone_ = false;
    bool initOk_ = false;
    std::string initVideoSurfaceId_;

    bool stopRequested_ = false;
    bool paused_ = false;
    bool frameAvailable_ = false;
    bool cameraDirty_ = true;
    bool resizePending_ = false;
    VrCameraState camera_;

    std::thread renderThread_;
    std::atomic<bool> threadStarted_{false};

    // GL / EGL / NativeImage resources (owned exclusively by renderThread_)
    OHNativeWindow* displayWindow_ = nullptr;
    EGLDisplay eglDisplay_ = EGL_NO_DISPLAY;
    EGLConfig eglConfig_ = nullptr;
    EGLContext eglContext_ = EGL_NO_CONTEXT;
    EGLSurface eglSurface_ = EGL_NO_SURFACE;
    GLuint program_ = 0;
    GLint locPos_ = -1;
    GLint locTex_ = -1;
    GLint locTexMat_ = -1;
    GLint locCamRot_ = -1;
    GLint locAspect_ = -1;
    GLint locFovRad_ = -1;
    GLint locProjMode_ = -1;
    GLint locMirrored_ = -1;
    GLuint oesTexId_ = 0;
    OH_NativeImage* nativeImage_ = nullptr;
    bool hasValidFrame_ = false;
    bool loggedFirstMatrix_ = false;
    float texMatrix_[16] = {
        1.0f, 0.0f, 0.0f, 0.0f,
        0.0f, 1.0f, 0.0f, 0.0f,
        0.0f, 0.0f, 1.0f, 0.0f,
        0.0f, 0.0f, 0.0f, 1.0f
    };
};

class VrSessionManager {
public:
    static VrSessionManager& Instance();

    int32_t CreateSession(uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx, std::string& outVideoSurfaceId);
    void ResizeSession(int32_t sessionId, int32_t widthPx, int32_t heightPx);
    void SetCamera(int32_t sessionId, const VrCameraState& cam);
    void SetPaused(int32_t sessionId, bool paused);
    void DestroySession(int32_t sessionId);

private:
    VrSessionManager() = default;
    std::shared_ptr<VrSession> Find(int32_t sessionId);

    std::mutex mapMu_;
    int32_t nextId_ = 1;
    std::unordered_map<int32_t, std::shared_ptr<VrSession>> sessions_;
};

} // namespace balabala_vr

#endif // BALABALA_VR_RENDERER_H
