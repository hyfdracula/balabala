#include "napi/native_api.h"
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

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"createSession", nullptr, CreateSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"resizeSession", nullptr, ResizeSessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setCamera", nullptr, SetCameraNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setPaused", nullptr, SetPausedNapi, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"destroySession", nullptr, DestroySessionNapi, nullptr, nullptr, nullptr, napi_default, nullptr}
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
