// Copyright (C) 2026 The Qt Company Ltd.
// SPDX-License-Identifier: LicenseRef-Qt-Commercial OR LGPL-3.0-only OR GPL-2.0-only OR GPL-3.0-only

#include "napi/native_api.h"
#include <NotificationKit/notification.h>
#include <arkui/native_node_napi.h>

#include <atomic>
#include <cstring>
#include <deque>
#include <mutex>
#include <string>
#include <vector>

namespace {

std::atomic<napi_threadsafe_function> StartingWindowRemover{ nullptr };
std::mutex PlatformHandlerMutex;
napi_threadsafe_function PlatformHandler = nullptr;
using PlatformEventHandler = bool (*)(const char *);
std::mutex PlatformEventMutex;
PlatformEventHandler PlatformEventCallback = nullptr;
std::deque<std::string> PendingPlatformEvents;

constexpr auto kMaxPlatformCommandBytes = size_t(768 * 1024);
constexpr auto kMaxPlatformEventBytes = size_t(16 * 1024);
constexpr auto kMaxPendingPlatformEvents = size_t(16);
constexpr auto kMaxPendingPlatformCommands = size_t(32);

std::mutex PendingCommandMutex;
std::deque<std::string> PendingPlatformCommands;

void DispatchPlatformEvent(std::string event) {
    if (event.empty() || event.size() > kMaxPlatformEventBytes) {
        return;
    }
    auto callback = PlatformEventHandler();
    {
        const std::lock_guard<std::mutex> lock(PlatformEventMutex);
        callback = PlatformEventCallback;
        if (!callback) {
            if (PendingPlatformEvents.size() == kMaxPendingPlatformEvents) {
                PendingPlatformEvents.pop_front();
            }
            PendingPlatformEvents.push_back(std::move(event));
            return;
        }
    }
    callback(event.c_str());
}

void FlushPlatformEvents(PlatformEventHandler handler) {
    if (!handler) {
        return;
    }
    auto pending = std::deque<std::string>();
    {
        const std::lock_guard<std::mutex> lock(PlatformEventMutex);
        pending.swap(PendingPlatformEvents);
    }
    auto kept = std::deque<std::string>();
    for (auto &event : pending) {
        if (!handler(event.c_str())) {
            kept.push_back(std::move(event));
        }
    }
    if (kept.empty()) {
        return;
    }
    const std::lock_guard<std::mutex> lock(PlatformEventMutex);
    for (auto &event : kept) {
        if (PendingPlatformEvents.size() == kMaxPendingPlatformEvents) {
            PendingPlatformEvents.pop_front();
        }
        PendingPlatformEvents.push_back(std::move(event));
    }
}

bool DispatchCommand(napi_threadsafe_function handler, const std::string &command) {
    if (napi_acquire_threadsafe_function(handler) != napi_ok) {
        return false;
    }
    auto data = new std::string(command);
    const auto status = napi_call_threadsafe_function(
            handler,
            data,
            napi_tsfn_nonblocking);
    napi_release_threadsafe_function(handler, napi_tsfn_release);
    if (status != napi_ok) {
        delete data;
        return false;
    }
    return true;
}

void QueueCommand(std::string command) {
    const std::lock_guard<std::mutex> lock(PendingCommandMutex);
    if (PendingPlatformCommands.size() == kMaxPendingPlatformCommands) {
        PendingPlatformCommands.pop_front();
    }
    PendingPlatformCommands.push_back(std::move(command));
}

void FlushPendingCommands(napi_threadsafe_function handler) {
    auto pending = std::deque<std::string>();
    {
        const std::lock_guard<std::mutex> lock(PendingCommandMutex);
        if (PendingPlatformCommands.empty()) {
            return;
        }
        pending.swap(PendingPlatformCommands);
    }
    for (auto &command : pending) {
        DispatchCommand(handler, command);
    }
}

void CallStartingWindowRemover(
        napi_env env,
        napi_value callback,
        void *context,
        void *data) {
    if (!env || !callback) {
        return;
    }
    napi_value receiver = nullptr;
    napi_get_undefined(env, &receiver);
    napi_call_function(env, receiver, callback, 0, nullptr, nullptr);
}

static napi_value RegisterStartingWindowRemover(
        napi_env env,
        napi_callback_info info) {
    auto argc = size_t(1);
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_value resourceName = nullptr;
    napi_create_string_utf8(
        env,
        "StartingWindowRemover",
        NAPI_AUTO_LENGTH,
        &resourceName);

    napi_threadsafe_function remover = nullptr;
    if (argc == 1
        && napi_create_threadsafe_function(
            env,
            args[0],
            nullptr,
            resourceName,
            1,
            1,
            nullptr,
            nullptr,
            nullptr,
            CallStartingWindowRemover,
            &remover) == napi_ok) {
        if (const auto previous = StartingWindowRemover.exchange(remover)) {
            napi_release_threadsafe_function(
                previous,
                napi_tsfn_abort);
        }
    }

    napi_value result = nullptr;
    napi_get_undefined(env, &result);
    return result;
}

void CallPlatformHandler(
        napi_env env,
        napi_value callback,
        void *context,
        void *data) {
    const auto command = static_cast<std::string*>(data);
    if (env && callback && command) {
        napi_value receiver = nullptr;
        napi_value argument = nullptr;
        napi_get_undefined(env, &receiver);
        napi_create_string_utf8(
            env,
            command->c_str(),
            command->size(),
            &argument);
        napi_call_function(env, receiver, callback, 1, &argument, nullptr);
    }
    delete command;
}

static napi_value RegisterPlatformHandler(
        napi_env env,
        napi_callback_info info) {
    auto argc = size_t(1);
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    napi_value resourceName = nullptr;
    napi_create_string_utf8(
        env,
        "TelegramPlatformHandler",
        NAPI_AUTO_LENGTH,
        &resourceName);

    napi_threadsafe_function handler = nullptr;
    napi_valuetype type = napi_undefined;
    if (argc == 1) {
        napi_typeof(env, args[0], &type);
    }
    if (type == napi_function
        && napi_create_threadsafe_function(
            env,
            args[0],
            nullptr,
            resourceName,
            64,
            1,
            nullptr,
            nullptr,
            nullptr,
            CallPlatformHandler,
            &handler) == napi_ok) {
        auto previous = napi_threadsafe_function();
        {
            const std::lock_guard<std::mutex> lock(PlatformHandlerMutex);
            previous = PlatformHandler;
            PlatformHandler = handler;
        }
        if (previous) {
            napi_release_threadsafe_function(previous, napi_tsfn_abort);
        }
        FlushPendingCommands(handler);
    }

    napi_value result = nullptr;
    napi_get_undefined(env, &result);
    return result;
}

static napi_value UnregisterPlatformHandler(
        napi_env env,
        napi_callback_info info) {
    auto previous = napi_threadsafe_function();
    {
        const std::lock_guard<std::mutex> lock(PlatformHandlerMutex);
        previous = PlatformHandler;
        PlatformHandler = nullptr;
    }
    if (previous) {
        napi_release_threadsafe_function(previous, napi_tsfn_abort);
    }

    napi_value result = nullptr;
    napi_get_undefined(env, &result);
    return result;
}

static napi_value SendPlatformEvent(
        napi_env env,
        napi_callback_info info) {
    auto argc = size_t(1);
    napi_value args[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    auto size = size_t();
    if (argc == 1
        && napi_get_value_string_utf8(
            env,
            args[0],
            nullptr,
            0,
            &size) == napi_ok
        && size > 0
        && size <= kMaxPlatformEventBytes) {
        auto buffer = std::vector<char>(size + 1);
        auto written = size_t();
        if (napi_get_value_string_utf8(
                env,
                args[0],
                buffer.data(),
                buffer.size(),
                &written) == napi_ok) {
            DispatchPlatformEvent(std::string(buffer.data(), written));
        }
    }

    napi_value result = nullptr;
    napi_get_undefined(env, &result);
    return result;
}

} // namespace

extern "C" __attribute__((visibility("default")))
void TelegramRemoveStartingWindow() {
    const auto remover = StartingWindowRemover.exchange(nullptr);
    if (!remover) {
        return;
    }
    napi_call_threadsafe_function(remover, nullptr, napi_tsfn_nonblocking);
    napi_release_threadsafe_function(remover, napi_tsfn_release);
}

extern "C" __attribute__((visibility("default")))
bool TelegramPlatformAvailable() {
    const std::lock_guard<std::mutex> lock(PlatformHandlerMutex);
    return PlatformHandler != nullptr;
}

extern "C" __attribute__((visibility("default")))
bool TelegramNotificationEnabled() {
    return OH_Notification_IsNotificationEnabled();
}

extern "C" __attribute__((visibility("default")))
void TelegramRegisterPlatformEventHandler(PlatformEventHandler handler) {
    {
        const std::lock_guard<std::mutex> lock(PlatformEventMutex);
        PlatformEventCallback = handler;
    }
    FlushPlatformEvents(handler);
}

extern "C" __attribute__((visibility("default")))
void TelegramFlushPlatformEvents() {
    auto handler = PlatformEventHandler();
    {
        const std::lock_guard<std::mutex> lock(PlatformEventMutex);
        handler = PlatformEventCallback;
    }
    FlushPlatformEvents(handler);
}

extern "C" __attribute__((visibility("default")))
bool TelegramPlatformCommand(const char *command) {
    if (!command) {
        return false;
    }
    const auto size = strnlen(command, kMaxPlatformCommandBytes + 1);
    if (!size || size > kMaxPlatformCommandBytes) {
        return false;
    }
    auto payload = std::string(command, size);
    auto handler = napi_threadsafe_function();
    {
        const std::lock_guard<std::mutex> lock(PlatformHandlerMutex);
        handler = PlatformHandler;
    }
    if (!handler) {
        QueueCommand(std::move(payload));
        return true;
    }
    FlushPendingCommands(handler);
    if (!DispatchCommand(handler, payload)) {
        QueueCommand(std::move(payload));
    }
    return true;
}

static napi_value Add(napi_env env, napi_callback_info info)
{
    size_t requireArgc = 2;
    size_t argc = 2;
    napi_value args[2] = {nullptr};

    napi_get_cb_info(env, info, &argc, args , nullptr, nullptr);

    napi_valuetype valuetype0;
    napi_typeof(env, args[0], &valuetype0);

    napi_valuetype valuetype1;
    napi_typeof(env, args[1], &valuetype1);

    double value0;
    napi_get_value_double(env, args[0], &value0);

    double value1;
    napi_get_value_double(env, args[1], &value1);

    napi_value sum;
    napi_create_double(env, value0 + value1, &sum);

    return sum;

}

static napi_value GetContentNodeHandle(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value argv[1] = { nullptr };
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);

    napi_value result = nullptr;
    ArkUI_NodeHandle handle = nullptr;
    const auto status = (argc < 1 || argv[0] == nullptr)
        ? ARKUI_ERROR_CODE_PARAM_INVALID
        : OH_ArkUI_GetNodeHandleFromNapiValue(env, argv[0], &handle);
    if (status != ARKUI_ERROR_CODE_NO_ERROR || handle == nullptr) {
        napi_get_undefined(env, &result);
        return result;
    }
    napi_create_double(
        env,
        static_cast<double>(reinterpret_cast<uintptr_t>(handle)),
        &result);
    return result;
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor desc[] = {
        { "add", nullptr, Add, nullptr, nullptr, nullptr, napi_default, nullptr },
        {
            "getContentNodeHandle",
            nullptr,
            GetContentNodeHandle,
            nullptr,
            nullptr,
            nullptr,
            napi_default,
            nullptr
        },
        {
            "registerStartingWindowRemover",
            nullptr,
            RegisterStartingWindowRemover,
            nullptr,
            nullptr,
            nullptr,
            napi_default,
            nullptr
        },
        {
            "registerPlatformHandler",
            nullptr,
            RegisterPlatformHandler,
            nullptr,
            nullptr,
            nullptr,
            napi_default,
            nullptr
        },
        {
            "sendPlatformEvent",
            nullptr,
            SendPlatformEvent,
            nullptr,
            nullptr,
            nullptr,
            napi_default,
            nullptr
        },
        {
            "unregisterPlatformHandler",
            nullptr,
            UnregisterPlatformHandler,
            nullptr,
            nullptr,
            nullptr,
            napi_default,
            nullptr
        }
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

static napi_module demoModule = {
    .nm_version =1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = ((void*)0),
    .reserved = { 0 },
};

extern "C" __attribute__((constructor)) void RegisterEntryModule(void)
{
    napi_module_register(&demoModule);
}
