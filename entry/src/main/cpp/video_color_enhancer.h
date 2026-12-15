#ifndef BALABALA_VIDEO_COLOR_ENHANCER_H
#define BALABALA_VIDEO_COLOR_ENHANCER_H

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
#include <multimedia/video_processing_engine/video_processing.h>
#include <multimedia/video_processing_engine/video_processing_types.h>
#include <native_buffer/native_buffer.h>
#include <native_image/native_image.h>
#include <native_window/external_window.h>

namespace balabala_color {

constexpr int32_t kColorModeVpeBt2020 = 1;
constexpr int32_t kColorModeGlVivid = 2;

class IColorSession {
public:
    virtual ~IColorSession() = default;
    virtual bool Start(std::string& outVideoSurfaceId) = 0;
    virtual void Resize(int32_t widthPx, int32_t heightPx) = 0;
    virtual void SetPaused(bool paused) = 0;
    virtual bool HasError() const = 0;
    virtual void StopAndCleanup() = 0;
};

class VpeColorSession final : public IColorSession {
public:
    VpeColorSession(uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx);
    ~VpeColorSession() override;

    bool Start(std::string& outVideoSurfaceId) override;
    void Resize(int32_t widthPx, int32_t heightPx) override;
    void SetPaused(bool paused) override;
    bool HasError() const override;
    void StopAndCleanup() override;

private:
    static void OnErrorStatic(OH_VideoProcessing* processor, VideoProcessing_ErrorCode error, void* userData);
    static void OnStateStatic(OH_VideoProcessing* processor, VideoProcessing_State state, void* userData);

    uint64_t displaySurfaceId_ = 0;
    int32_t widthPx_ = 1080;
    int32_t heightPx_ = 608;

    std::mutex mu_;
    bool cleaned_ = false;
    bool started_ = false;
    std::atomic<bool> hasError_{false};
    std::atomic<int32_t> lastError_{0};

    OHNativeWindow* outWindow_ = nullptr;
    OHNativeWindow* inWindow_ = nullptr;
    OH_VideoProcessing* processor_ = nullptr;
    VideoProcessing_Callback* callback_ = nullptr;
};

class GlColorSession final : public IColorSession {
public:
    GlColorSession(uint64_t displaySurfaceId, int32_t widthPx, int32_t heightPx);
    ~GlColorSession() override;

    bool Start(std::string& outVideoSurfaceId) override;
    void Resize(int32_t widthPx, int32_t heightPx) override;
    void SetPaused(bool paused) override;
    bool HasError() const override;
    void StopAndCleanup() override;

private:
    static void OnFrameAvailableStatic(void* context);
    void OnFrameAvailable();
    void RenderLoop();
    bool InitEglAndGl(std::string& outVideoSurfaceId);
    void CleanupEglAndGl();
    bool CompileProgram();
    void DrawFrame();

    uint64_t displaySurfaceId_ = 0;
    int32_t widthPx_ = 1080;
    int32_t heightPx_ = 608;

    std::mutex mu_;
    std::condition_variable cv_;
    std::condition_variable initCv_;
    bool initDone_ = false;
    bool initOk_ = false;
    std::string initVideoSurfaceId_;

    bool stopRequested_ = false;
    bool paused_ = false;
    bool frameAvailable_ = false;
    bool dirty_ = true;
    bool resizePending_ = false;

    std::thread renderThread_;
    std::atomic<bool> threadStarted_{false};
    std::atomic<bool> hasError_{false};

    OHNativeWindow* displayWindow_ = nullptr;
    EGLDisplay eglDisplay_ = EGL_NO_DISPLAY;
    EGLConfig eglConfig_ = nullptr;
    EGLContext eglContext_ = EGL_NO_CONTEXT;
    EGLSurface eglSurface_ = EGL_NO_SURFACE;
    GLuint program_ = 0;
    GLint locPos_ = -1;
    GLint locTex_ = -1;
    GLint locTexMat_ = -1;
    GLuint oesTexId_ = 0;
    OH_NativeImage* nativeImage_ = nullptr;
    bool hasValidFrame_ = false;
    float texMatrix_[16] = {
        1.0f, 0.0f, 0.0f, 0.0f,
        0.0f, 1.0f, 0.0f, 0.0f,
        0.0f, 0.0f, 1.0f, 0.0f,
        0.0f, 0.0f, 0.0f, 1.0f
    };
};

class ColorSessionManager {
public:
    static ColorSessionManager& Instance();

    bool IsVpeSdr2HdrSupported();
    int32_t CreateSession(
        uint64_t displaySurfaceId,
        int32_t widthPx,
        int32_t heightPx,
        int32_t mode,
        std::string& outVideoSurfaceId
    );
    void ResizeSession(int32_t sessionId, int32_t widthPx, int32_t heightPx);
    void SetPaused(int32_t sessionId, bool paused);
    bool HasError(int32_t sessionId);
    void DestroySession(int32_t sessionId);

private:
    ColorSessionManager() = default;
    std::shared_ptr<IColorSession> Find(int32_t sessionId);

    std::mutex mapMu_;
    int32_t nextId_ = 1;
    std::unordered_map<int32_t, std::shared_ptr<IColorSession>> sessions_;
};

} // namespace balabala_color

#endif // BALABALA_VIDEO_COLOR_ENHANCER_H
