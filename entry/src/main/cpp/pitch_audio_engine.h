#ifndef BALABALA_PITCH_AUDIO_ENGINE_H
#define BALABALA_PITCH_AUDIO_ENGINE_H

#include <cstdint>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>

namespace balabala_pitch {

enum PitchAudioState : int32_t {
    PITCH_STATE_IDLE = 0,
    PITCH_STATE_OPENING = 1,
    PITCH_STATE_READY = 2,
    PITCH_STATE_PLAYING = 3,
    PITCH_STATE_PAUSED = 4,
    PITCH_STATE_ENDED = 5,
    PITCH_STATE_ERROR = 6
};

struct PitchAudioStatus {
    int32_t state = PITCH_STATE_IDLE;
    bool ready = false;
    bool healthy = true;
    int64_t positionMs = 0;
    int64_t driftMs = 0;
    int32_t sampleRate = 0;
    int32_t channels = 0;
    std::string error;
};

class PitchAudioSession;

class PitchAudioSessionManager {
public:
    static PitchAudioSessionManager& Instance();

    int32_t CreateSession();
    bool OpenUri(
        int32_t sessionId,
        const std::string& uri,
        int64_t startPosMs,
        double speed,
        float volume,
        int32_t usageMode
    );
    void SetPlaying(int32_t sessionId, bool playing);
    void SetSpeed(int32_t sessionId, double speed);
    void SetVolume(int32_t sessionId, float volume);
    void Seek(int32_t sessionId, int64_t targetMs);
    void SyncMasterTime(int32_t sessionId, int64_t masterPosMs, bool masterPlaying);
    PitchAudioStatus GetStatus(int32_t sessionId);
    void StopSession(int32_t sessionId);
    void DestroySession(int32_t sessionId);

private:
    PitchAudioSessionManager() = default;
    std::shared_ptr<PitchAudioSession> FindSession(int32_t sessionId);

    std::mutex mutex_;
    int32_t nextSessionId_ = 1;
    std::unordered_map<int32_t, std::shared_ptr<PitchAudioSession>> sessions_;
};

} // namespace balabala_pitch

#endif // BALABALA_PITCH_AUDIO_ENGINE_H
