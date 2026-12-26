#include "napi/native_api.h"
#include "audio_transcoder.h"
#include "mp4_remuxer.h"
#include "pitch_audio_engine.h"
#include "video_color_enhancer.h"
#include "vr_renderer.h"

#include <cstdlib>
#include <string>

namespace {

std::string ReadNapiString(napi_env env, napi_value val) {
    size_t len = 0;
    if (napi_get_value_string_utf8(env, val, nullptr, 0, &len) != napi_ok || len == 0) {
        return "";
    }
    std::string out(len, '\0');
    size_t copied = 0;
    if (napi_get_value_string_utf8(env, val, &out[0], len + 1, &copied) != napi_ok) {
        return "";
    }
    out.resize(copied);
    return out;
}

uint64_t ParseSurfaceId(const std::string& s) {
    if (s.empty()) {
        return 0;
    }
    char* endPtr = nullptr;
    unsigned long long v = std::strtoull(s.c_str(), &endPtr, 10);
    if (endPtr == s.c_str()) {
        return 0;
    }
    return static_cast<uint64_t>(v);
}

napi_value CreateSessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    int32_t sessionId = 0;
    std::string videoSid;
    if (argc >= 3) {
        const std::string displaySidStr = ReadNapiString(env, args[0]);
        const uint64_t displaySid = ParseSurfaceId(displaySidStr);
        int32_t w = 0;
        int32_t h = 0;
        napi_get_value_int32(env, args[1], &w);
        napi_get_value_int32(env, args[2], &h);
        if (displaySid != 0) {
            sessionId = balabala_vr::VrSessionManager::Instance().CreateSession(displaySid, w, h, videoSid);
        }
    }

    napi_value result = nullptr;
    napi_create_object(env, &result);
    napi_value sidVal = nullptr;
    napi_create_int32(env, sessionId, &sidVal);
    napi_set_named_property(env, result, "sessionId", sidVal);
    napi_value vsidVal = nullptr;
    napi_create_string_utf8(env, videoSid.c_str(), videoSid.size(), &vsidVal);
    napi_set_named_property(env, result, "videoSurfaceId", vsidVal);
    return result;
}

napi_value ResizeSessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 3) {
        int32_t sessionId = 0;
        int32_t w = 0;
        int32_t h = 0;
        napi_get_value_int32(env, args[0], &sessionId);
        napi_get_value_int32(env, args[1], &w);
        napi_get_value_int32(env, args[2], &h);
        balabala_vr::VrSessionManager::Instance().ResizeSession(sessionId, w, h);
    }
    return nullptr;
}

napi_value SetCameraNapi(napi_env env, napi_callback_info info) {
    size_t argc = 7;
    napi_value args[7] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 7) {
        int32_t sessionId = 0;
        double yaw = 0.0;
        double pitch = 0.0;
        double roll = 0.0;
        double fov = 80.0;
        int32_t projMode = 0;
        bool mirrored = false;
        napi_get_value_int32(env, args[0], &sessionId);
        napi_get_value_double(env, args[1], &yaw);
        napi_get_value_double(env, args[2], &pitch);
        napi_get_value_double(env, args[3], &roll);
        napi_get_value_double(env, args[4], &fov);
        napi_get_value_int32(env, args[5], &projMode);
        napi_get_value_bool(env, args[6], &mirrored);

        balabala_vr::VrCameraState cam;
        cam.yawDeg = static_cast<float>(yaw);
        cam.pitchDeg = static_cast<float>(pitch);
        cam.rollDeg = static_cast<float>(roll);
        cam.fovDeg = static_cast<float>(fov);
        cam.projectionMode = projMode;
        cam.mirrored = mirrored;
        balabala_vr::VrSessionManager::Instance().SetCamera(sessionId, cam);
    }
    return nullptr;
}

napi_value SetPausedNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 2) {
        int32_t sessionId = 0;
        bool paused = false;
        napi_get_value_int32(env, args[0], &sessionId);
        napi_get_value_bool(env, args[1], &paused);
        balabala_vr::VrSessionManager::Instance().SetPaused(sessionId, paused);
    }
    return nullptr;
}

napi_value DestroySessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 1) {
        int32_t sessionId = 0;
        napi_get_value_int32(env, args[0], &sessionId);
        balabala_vr::VrSessionManager::Instance().DestroySession(sessionId);
    }
    return nullptr;
}

napi_value IsVpeSdr2HdrSupportedNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool forceRefresh = false;
    if (argc >= 1 && args[0] != nullptr) {
        napi_valuetype vtype = napi_undefined;
        if (napi_typeof(env, args[0], &vtype) == napi_ok && vtype == napi_boolean) {
            napi_get_value_bool(env, args[0], &forceRefresh);
        }
    }
    const bool ok = balabala_color::ColorSessionManager::Instance().IsVpeSdr2HdrSupported(forceRefresh);
    napi_value result = nullptr;
    napi_get_boolean(env, ok, &result);
    return result;
}

napi_value GetVpeSdr2HdrProbeStateNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool forceRefresh = false;
    if (argc >= 1 && args[0] != nullptr) {
        napi_valuetype vtype = napi_undefined;
        if (napi_typeof(env, args[0], &vtype) == napi_ok && vtype == napi_boolean) {
            napi_get_value_bool(env, args[0], &forceRefresh);
        }
    }
    const balabala_color::VpeProbeInfo probe =
        balabala_color::ColorSessionManager::Instance().GetVpeSdr2HdrProbeInfo(forceRefresh);
    napi_value result = nullptr;
    napi_create_object(env, &result);

    napi_value vTier = nullptr;
    napi_create_int32(env, probe.tier, &vTier);
    napi_set_named_property(env, result, "tier", vTier);

    napi_value vEnvOk = nullptr;
    napi_get_boolean(env, probe.envOk, &vEnvOk);
    napi_set_named_property(env, result, "envOk", vEnvOk);

    napi_value vExact = nullptr;
    napi_get_boolean(env, probe.exactSdr2Hdr, &vExact);
    napi_set_named_property(env, result, "exactSdr2Hdr", vExact);

    napi_value vBaseCsc = nullptr;
    napi_get_boolean(env, probe.baseCscSupported, &vBaseCsc);
    napi_set_named_property(env, result, "baseCsc", vBaseCsc);

    napi_value vCreateOk = nullptr;
    napi_get_boolean(env, probe.cscCreateOk, &vCreateOk);
    napi_set_named_property(env, result, "cscCreate", vCreateOk);

    return result;
}

napi_value CreateColorSessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4] = {nullptr, nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    int32_t sessionId = 0;
    std::string videoSid;
    if (argc >= 4) {
        const std::string displaySidStr = ReadNapiString(env, args[0]);
        const uint64_t displaySid = ParseSurfaceId(displaySidStr);
        int32_t w = 0;
        int32_t h = 0;
        int32_t mode = 0;
        napi_get_value_int32(env, args[1], &w);
        napi_get_value_int32(env, args[2], &h);
        napi_get_value_int32(env, args[3], &mode);
        if (displaySid != 0) {
            sessionId = balabala_color::ColorSessionManager::Instance().CreateSession(
                displaySid, w, h, mode, videoSid);
        }
    }

    napi_value result = nullptr;
    napi_create_object(env, &result);
    napi_value sidVal = nullptr;
    napi_create_int32(env, sessionId, &sidVal);
    napi_set_named_property(env, result, "sessionId", sidVal);
    napi_value vsidVal = nullptr;
    napi_create_string_utf8(env, videoSid.c_str(), videoSid.size(), &vsidVal);
    napi_set_named_property(env, result, "videoSurfaceId", vsidVal);
    return result;
}

napi_value ResizeColorSessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 3) {
        int32_t sessionId = 0;
        int32_t w = 0;
        int32_t h = 0;
        napi_get_value_int32(env, args[0], &sessionId);
        napi_get_value_int32(env, args[1], &w);
        napi_get_value_int32(env, args[2], &h);
        balabala_color::ColorSessionManager::Instance().ResizeSession(sessionId, w, h);
    }
    return nullptr;
}

napi_value SetColorPausedNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 2) {
        int32_t sessionId = 0;
        bool paused = false;
        napi_get_value_int32(env, args[0], &sessionId);
        napi_get_value_bool(env, args[1], &paused);
        balabala_color::ColorSessionManager::Instance().SetPaused(sessionId, paused);
    }
    return nullptr;
}

napi_value HasColorSessionErrorNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool hasErr = false;
    if (argc >= 1) {
        int32_t sessionId = 0;
        napi_get_value_int32(env, args[0], &sessionId);
        hasErr = balabala_color::ColorSessionManager::Instance().HasError(sessionId);
    }
    napi_value result = nullptr;
    napi_get_boolean(env, hasErr, &result);
    return result;
}

napi_value GetColorSessionErrorCodeNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t errCode = 0;
    if (argc >= 1) {
        int32_t sessionId = 0;
        napi_get_value_int32(env, args[0], &sessionId);
        errCode = balabala_color::ColorSessionManager::Instance().LastError(sessionId);
    }
    napi_value result = nullptr;
    napi_create_int32(env, errCode, &result);
    return result;
}

napi_value DestroyColorSessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 1) {
        int32_t sessionId = 0;
        napi_get_value_int32(env, args[0], &sessionId);
        balabala_color::ColorSessionManager::Instance().DestroySession(sessionId);
    }
    return nullptr;
}

struct AudioTranscodeAsyncBaton {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string srcPath;
    std::string dstPath;
    int32_t targetBitrateBps = 64000;
    int64_t maxOutputBytes = 0;
    balabala_audio::AudioTranscodeResult result;
};

void ExecuteAudioTranscodeWork(napi_env /*env*/, void* data) {
    auto* baton = static_cast<AudioTranscodeAsyncBaton*>(data);
    if (baton == nullptr) {
        return;
    }
    baton->result = balabala_audio::TranscodeAudioToAacFile(
        baton->srcPath,
        baton->dstPath,
        baton->targetBitrateBps,
        baton->maxOutputBytes
    );
}

void CompleteAudioTranscodeWork(napi_env env, napi_status status, void* data) {
    auto* baton = static_cast<AudioTranscodeAsyncBaton*>(data);
    if (baton == nullptr) {
        return;
    }
    napi_value obj = nullptr;
    napi_create_object(env, &obj);

    const bool ok = (status == napi_ok) && baton->result.ok;
    napi_value vOk = nullptr;
    napi_get_boolean(env, ok, &vOk);
    napi_set_named_property(env, obj, "ok", vOk);

    napi_value vBytes = nullptr;
    napi_create_double(env, static_cast<double>(baton->result.outputBytes), &vBytes);
    napi_set_named_property(env, obj, "outputBytes", vBytes);

    napi_value vDur = nullptr;
    napi_create_double(env, static_cast<double>(baton->result.durationMs), &vDur);
    napi_set_named_property(env, obj, "durationMs", vDur);

    napi_value vTrunc = nullptr;
    napi_get_boolean(env, baton->result.truncated, &vTrunc);
    napi_set_named_property(env, obj, "truncated", vTrunc);

    napi_value vSrcBr = nullptr;
    napi_create_double(env, static_cast<double>(baton->result.sourceBitrateBps), &vSrcBr);
    napi_set_named_property(env, obj, "sourceBitrateBps", vSrcBr);

    const std::string errStr = ok ? "" : (baton->result.error.empty() ? "async_work_failed" : baton->result.error);
    napi_value vErr = nullptr;
    napi_create_string_utf8(env, errStr.c_str(), errStr.size(), &vErr);
    napi_set_named_property(env, obj, "error", vErr);

    napi_resolve_deferred(env, baton->deferred, obj);
    if (baton->work != nullptr) {
        napi_delete_async_work(env, baton->work);
    }
    delete baton;
}

napi_value TranscodeAudioToAacNapi(napi_env env, napi_callback_info info) {
    size_t argc = 4;
    napi_value args[4] = {nullptr, nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    auto* baton = new AudioTranscodeAsyncBaton();
    if (argc >= 2) {
        baton->srcPath = ReadNapiString(env, args[0]);
        baton->dstPath = ReadNapiString(env, args[1]);
    }
    if (argc >= 3) {
        int32_t br = 64000;
        if (napi_get_value_int32(env, args[2], &br) == napi_ok && br > 0) {
            baton->targetBitrateBps = br;
        }
    }
    if (argc >= 4) {
        double maxB = 0;
        if (napi_get_value_double(env, args[3], &maxB) == napi_ok && maxB > 0) {
            baton->maxOutputBytes = static_cast<int64_t>(maxB);
        }
    }

    napi_value promise = nullptr;
    if (napi_create_promise(env, &baton->deferred, &promise) != napi_ok) {
        delete baton;
        return nullptr;
    }

    napi_value workName = nullptr;
    napi_create_string_utf8(env, "TranscodeAudioToAac", NAPI_AUTO_LENGTH, &workName);
    if (napi_create_async_work(
            env, nullptr, workName, ExecuteAudioTranscodeWork, CompleteAudioTranscodeWork, baton, &baton->work) != napi_ok ||
        napi_queue_async_work(env, baton->work) != napi_ok) {
        napi_value errObj = nullptr;
        napi_create_object(env, &errObj);
        napi_value vOk = nullptr;
        napi_get_boolean(env, false, &vOk);
        napi_set_named_property(env, errObj, "ok", vOk);
        napi_value vZero = nullptr;
        napi_create_double(env, 0.0, &vZero);
        napi_set_named_property(env, errObj, "outputBytes", vZero);
        napi_set_named_property(env, errObj, "durationMs", vZero);
        napi_set_named_property(env, errObj, "sourceBitrateBps", vZero);
        napi_value vFalse = nullptr;
        napi_get_boolean(env, false, &vFalse);
        napi_set_named_property(env, errObj, "truncated", vFalse);
        napi_value vErr = nullptr;
        napi_create_string_utf8(env, "queue_async_work_failed", NAPI_AUTO_LENGTH, &vErr);
        napi_set_named_property(env, errObj, "error", vErr);
        napi_resolve_deferred(env, baton->deferred, errObj);
        if (baton->work != nullptr) {
            napi_delete_async_work(env, baton->work);
        }
        delete baton;
    }
    return promise;
}

struct Mp4RemuxAsyncBaton {
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    std::string videoPath;
    std::string audioPath;
    std::string outputPath;
    balabala_remux::Mp4RemuxResult result;
};

void ExecuteMp4RemuxWork(napi_env /*env*/, void* data) {
    auto* baton = static_cast<Mp4RemuxAsyncBaton*>(data);
    if (baton == nullptr) {
        return;
    }
    baton->result = balabala_remux::MuxDashFilesToMp4(
        baton->videoPath,
        baton->audioPath,
        baton->outputPath
    );
}

void CompleteMp4RemuxWork(napi_env env, napi_status status, void* data) {
    auto* baton = static_cast<Mp4RemuxAsyncBaton*>(data);
    if (baton == nullptr) {
        return;
    }
    napi_value obj = nullptr;
    napi_create_object(env, &obj);

    const bool ok = (status == napi_ok) && baton->result.ok;
    napi_value vOk = nullptr;
    napi_get_boolean(env, ok, &vOk);
    napi_set_named_property(env, obj, "ok", vOk);

    napi_value vBytes = nullptr;
    napi_create_double(env, static_cast<double>(baton->result.outputBytes), &vBytes);
    napi_set_named_property(env, obj, "outputBytes", vBytes);

    napi_value vDur = nullptr;
    napi_create_double(env, static_cast<double>(baton->result.durationMs), &vDur);
    napi_set_named_property(env, obj, "durationMs", vDur);

    napi_value vVid = nullptr;
    napi_create_int32(env, baton->result.videoFrames, &vVid);
    napi_set_named_property(env, obj, "videoFrames", vVid);

    napi_value vAud = nullptr;
    napi_create_int32(env, baton->result.audioFrames, &vAud);
    napi_set_named_property(env, obj, "audioFrames", vAud);

    const std::string errStr = ok ? "" : (baton->result.error.empty() ? "async_work_failed" : baton->result.error);
    napi_value vErr = nullptr;
    napi_create_string_utf8(env, errStr.c_str(), errStr.size(), &vErr);
    napi_set_named_property(env, obj, "error", vErr);

    napi_resolve_deferred(env, baton->deferred, obj);
    if (baton->work != nullptr) {
        napi_delete_async_work(env, baton->work);
    }
    delete baton;
}

napi_value MuxDashToMp4Napi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    auto* baton = new Mp4RemuxAsyncBaton();
    if (argc >= 1 && args[0] != nullptr) {
        baton->videoPath = ReadNapiString(env, args[0]);
    }
    if (argc >= 2 && args[1] != nullptr) {
        baton->audioPath = ReadNapiString(env, args[1]);
    }
    if (argc >= 3 && args[2] != nullptr) {
        baton->outputPath = ReadNapiString(env, args[2]);
    }

    napi_value promise = nullptr;
    if (napi_create_promise(env, &baton->deferred, &promise) != napi_ok) {
        delete baton;
        return nullptr;
    }

    napi_value workName = nullptr;
    napi_create_string_utf8(env, "MuxDashToMp4", NAPI_AUTO_LENGTH, &workName);
    if (napi_create_async_work(
            env, nullptr, workName, ExecuteMp4RemuxWork, CompleteMp4RemuxWork, baton, &baton->work) != napi_ok ||
        napi_queue_async_work(env, baton->work) != napi_ok) {
        napi_value errObj = nullptr;
        napi_create_object(env, &errObj);
        napi_value vOk = nullptr;
        napi_get_boolean(env, false, &vOk);
        napi_set_named_property(env, errObj, "ok", vOk);
        napi_value vZero = nullptr;
        napi_create_double(env, 0.0, &vZero);
        napi_set_named_property(env, errObj, "outputBytes", vZero);
        napi_set_named_property(env, errObj, "durationMs", vZero);
        napi_value vZeroInt = nullptr;
        napi_create_int32(env, 0, &vZeroInt);
        napi_set_named_property(env, errObj, "videoFrames", vZeroInt);
        napi_set_named_property(env, errObj, "audioFrames", vZeroInt);
        napi_value vErr = nullptr;
        napi_create_string_utf8(env, "queue_async_work_failed", NAPI_AUTO_LENGTH, &vErr);
        napi_set_named_property(env, errObj, "error", vErr);
        napi_resolve_deferred(env, baton->deferred, errObj);
        if (baton->work != nullptr) {
            napi_delete_async_work(env, baton->work);
        }
        delete baton;
    }
    return promise;
}

napi_value CreatePitchAudioSessionNapi(napi_env env, napi_callback_info /*info*/) {
    const int32_t sid = balabala_pitch::PitchAudioSessionManager::Instance().CreateSession();
    napi_value result = nullptr;
    napi_create_int32(env, sid, &result);
    return result;
}

napi_value OpenPitchAudioUriNapi(napi_env env, napi_callback_info info) {
    size_t argc = 6;
    napi_value args[6] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    bool ok = false;
    if (argc >= 6) {
        int32_t sid = 0;
        double startPosMs = 0.0;
        double speed = 1.0;
        double volume = 1.0;
        int32_t usageMode = 0;
        napi_get_value_int32(env, args[0], &sid);
        const std::string uri = ReadNapiString(env, args[1]);
        napi_get_value_double(env, args[2], &startPosMs);
        napi_get_value_double(env, args[3], &speed);
        napi_get_value_double(env, args[4], &volume);
        napi_get_value_int32(env, args[5], &usageMode);
        if (sid > 0 && !uri.empty()) {
            ok = balabala_pitch::PitchAudioSessionManager::Instance().OpenUri(
                sid,
                uri,
                static_cast<int64_t>(startPosMs),
                speed,
                static_cast<float>(volume),
                usageMode
            );
        }
    }
    napi_value result = nullptr;
    napi_get_boolean(env, ok, &result);
    return result;
}

napi_value SetPitchAudioPlayingNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 2) {
        int32_t sid = 0;
        bool playing = false;
        napi_get_value_int32(env, args[0], &sid);
        napi_get_value_bool(env, args[1], &playing);
        balabala_pitch::PitchAudioSessionManager::Instance().SetPlaying(sid, playing);
    }
    return nullptr;
}

napi_value SetPitchAudioSpeedNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 2) {
        int32_t sid = 0;
        double speed = 1.0;
        napi_get_value_int32(env, args[0], &sid);
        napi_get_value_double(env, args[1], &speed);
        balabala_pitch::PitchAudioSessionManager::Instance().SetSpeed(sid, speed);
    }
    return nullptr;
}

napi_value SetPitchAudioVolumeNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 2) {
        int32_t sid = 0;
        double volume = 1.0;
        napi_get_value_int32(env, args[0], &sid);
        napi_get_value_double(env, args[1], &volume);
        balabala_pitch::PitchAudioSessionManager::Instance().SetVolume(sid, static_cast<float>(volume));
    }
    return nullptr;
}

napi_value SeekPitchAudioNapi(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value args[2] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 2) {
        int32_t sid = 0;
        double targetMs = 0.0;
        napi_get_value_int32(env, args[0], &sid);
        napi_get_value_double(env, args[1], &targetMs);
        balabala_pitch::PitchAudioSessionManager::Instance().Seek(sid, static_cast<int64_t>(targetMs));
    }
    return nullptr;
}

napi_value SyncPitchAudioMasterTimeNapi(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value args[3] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 3) {
        int32_t sid = 0;
        double masterPosMs = 0.0;
        bool masterPlaying = false;
        napi_get_value_int32(env, args[0], &sid);
        napi_get_value_double(env, args[1], &masterPosMs);
        napi_get_value_bool(env, args[2], &masterPlaying);
        balabala_pitch::PitchAudioSessionManager::Instance().SyncMasterTime(
            sid, static_cast<int64_t>(masterPosMs), masterPlaying
        );
    }
    return nullptr;
}

napi_value GetPitchAudioStatusNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    balabala_pitch::PitchAudioStatus st;
    if (argc >= 1) {
        int32_t sid = 0;
        napi_get_value_int32(env, args[0], &sid);
        st = balabala_pitch::PitchAudioSessionManager::Instance().GetStatus(sid);
    }
    napi_value obj = nullptr;
    napi_create_object(env, &obj);

    napi_value vState = nullptr;
    napi_create_int32(env, st.state, &vState);
    napi_set_named_property(env, obj, "state", vState);

    napi_value vReady = nullptr;
    napi_get_boolean(env, st.ready, &vReady);
    napi_set_named_property(env, obj, "ready", vReady);

    napi_value vHealthy = nullptr;
    napi_get_boolean(env, st.healthy, &vHealthy);
    napi_set_named_property(env, obj, "healthy", vHealthy);

    napi_value vPos = nullptr;
    napi_create_double(env, static_cast<double>(st.positionMs), &vPos);
    napi_set_named_property(env, obj, "positionMs", vPos);

    napi_value vDrift = nullptr;
    napi_create_double(env, static_cast<double>(st.driftMs), &vDrift);
    napi_set_named_property(env, obj, "driftMs", vDrift);

    napi_value vSr = nullptr;
    napi_create_int32(env, st.sampleRate, &vSr);
    napi_set_named_property(env, obj, "sampleRate", vSr);

    napi_value vCh = nullptr;
    napi_create_int32(env, st.channels, &vCh);
    napi_set_named_property(env, obj, "channels", vCh);

    napi_value vErr = nullptr;
    napi_create_string_utf8(env, st.error.c_str(), st.error.size(), &vErr);
    napi_set_named_property(env, obj, "error", vErr);
    return obj;
}

napi_value StopPitchAudioSessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 1) {
        int32_t sid = 0;
        napi_get_value_int32(env, args[0], &sid);
        balabala_pitch::PitchAudioSessionManager::Instance().StopSession(sid);
    }
    return nullptr;
}

napi_value DestroyPitchAudioSessionNapi(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    if (argc >= 1) {
        int32_t sid = 0;
        napi_get_value_int32(env, args[0], &sid);
        balabala_pitch::PitchAudioSessionManager::Instance().DestroySession(sid);
    }
    return nullptr;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"createSession", nullptr, CreateSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"resizeSession", nullptr, ResizeSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setCamera", nullptr, SetCameraNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPaused", nullptr, SetPausedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"destroySession", nullptr, DestroySessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"isVpeSdr2HdrSupported", nullptr, IsVpeSdr2HdrSupportedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getVpeSdr2HdrProbeState", nullptr, GetVpeSdr2HdrProbeStateNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"createColorSession", nullptr, CreateColorSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"resizeColorSession", nullptr, ResizeColorSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setColorPaused", nullptr, SetColorPausedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"hasColorSessionError", nullptr, HasColorSessionErrorNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getColorSessionErrorCode", nullptr, GetColorSessionErrorCodeNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"destroyColorSession", nullptr, DestroyColorSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"transcodeAudioToAac", nullptr, TranscodeAudioToAacNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"muxDashToMp4", nullptr, MuxDashToMp4Napi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"createPitchAudioSession", nullptr, CreatePitchAudioSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"openPitchAudioUri", nullptr, OpenPitchAudioUriNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPitchAudioPlaying", nullptr, SetPitchAudioPlayingNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPitchAudioSpeed", nullptr, SetPitchAudioSpeedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPitchAudioVolume", nullptr, SetPitchAudioVolumeNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"seekPitchAudio", nullptr, SeekPitchAudioNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"syncPitchAudioMasterTime", nullptr, SyncPitchAudioMasterTimeNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getPitchAudioStatus", nullptr, GetPitchAudioStatusNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stopPitchAudioSession", nullptr, StopPitchAudioSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"destroyPitchAudioSession", nullptr, DestroyPitchAudioSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module g_vrRenderModule = {
    1,
    0,
    nullptr,
    Init,
    "vr_render",
    ((void*)0),
    {0}
};

} // namespace

extern "C" __attribute__((constructor)) void RegisterVrRenderModule(void) {
    napi_module_register(&g_vrRenderModule);
}
