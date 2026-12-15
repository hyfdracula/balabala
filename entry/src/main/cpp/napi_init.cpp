#include "napi/native_api.h"
#include "audio_transcoder.h"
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

napi_value IsVpeSdr2HdrSupportedNapi(napi_env env, napi_callback_info /*info*/) {
    const bool ok = balabala_color::ColorSessionManager::Instance().IsVpeSdr2HdrSupported();
    napi_value result = nullptr;
    napi_get_boolean(env, ok, &result);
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

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"createSession", nullptr, CreateSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"resizeSession", nullptr, ResizeSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setCamera", nullptr, SetCameraNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPaused", nullptr, SetPausedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"destroySession", nullptr, DestroySessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"isVpeSdr2HdrSupported", nullptr, IsVpeSdr2HdrSupportedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"createColorSession", nullptr, CreateColorSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"resizeColorSession", nullptr, ResizeColorSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setColorPaused", nullptr, SetColorPausedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"hasColorSessionError", nullptr, HasColorSessionErrorNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"destroyColorSession", nullptr, DestroyColorSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"transcodeAudioToAac", nullptr, TranscodeAudioToAacNapi, nullptr, nullptr, nullptr, napi_default, nullptr}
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
