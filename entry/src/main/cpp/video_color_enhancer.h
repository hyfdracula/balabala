#ifndef BALABALA_VIDEO_COLOR_ENHANCER_H
#define BALABALA_VIDEO_COLOR_ENHANCER_H

#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>

#include <multimedia/video_processing_engine/video_processing.h>
#include <multimedia/video_processing_engine/video_processing_types.h>
#include <native_buffer/native_buffer.h>
#include <native_window/external_window.h>

namespace balabala_color {

constexpr int32_t kColorModeVpeBt2020 = 1;
constexpr int32_t kVpeProbeTierUnsupported = 0;
constexpr int32_t kVpeProbeTierEngineFallback = 1;
constexpr int32_t kVpeProbeTierExactSdr2Hdr = 2;

struct VpeProbeInfo {
    int32_t tier = kVpeProbeTierUnsupported;
    bool envOk = false;
    bool exactSdr2Hdr = false;
    bool baseCscSupported = false;
    bool cscCreateOk = false;
};

class IColorSession {
public:
    virtual ~IColorSession() = default;
    virtual bool Start(std::string& outVideoSurfaceId) = 0;
    virtual void Resize(int32_t widthPx, int32_t heightPx) = 0;
    virtual void SetPaused(bool paused) = 0;
    virtual bool HasError() const = 0;
    virtual int32_t LastError() const = 0;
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
    int32_t LastError() const override;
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
    int32_t compatFormat_ = -1;
    std::atomic<bool> hasError_{false};
    std::atomic<int32_t> lastError_{0};

    OHNativeWindow* outWindow_ = nullptr;
    OHNativeWindow* inWindow_ = nullptr;
    OH_VideoProcessing* processor_ = nullptr;
    VideoProcessing_Callback* callback_ = nullptr;
};

class ColorSessionManager {
public:
    static ColorSessionManager& Instance();

    bool IsVpeSdr2HdrSupported(bool forceRefresh = false);
    VpeProbeInfo GetVpeSdr2HdrProbeInfo(bool forceRefresh = false);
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
    int32_t LastError(int32_t sessionId);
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
