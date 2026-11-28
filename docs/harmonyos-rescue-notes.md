# HarmonyOS Rescue Notes (`harmonyos-v6.9.3-rescue`)

This branch was reconstructed on 2026-11-28 after a partial permanent deletion of the local working tree (`tdesktop/`), starting from the last pushed remote commit `fea8c36` (2026-07-18).

## What Was Fully Recovered

1. **Verbatim from surviving disk (state as of 2026-11-10, commit `ca51a14`)**:
   - Entire `harmonyos/` ArkTS / NAPI shell project (`PlatformBridge.ets`, `QArkWebHost.ets`, `QMediaSession.ets`, `QStatusBarTray.ets`, `WindowDebugLog.ets`, `QAbility.ets`, `MainWindowNativeNode.ets`, `hello.cpp`, tray/layered icons; `build-profile.json5` signing credentials intentionally stripped).
   - Entire `patches/` tree (`qtbase` `0001..0008`, `openal-soft`, `openssl`, `tg_owt` `0002..0004`, `ada`, `opus`, `tde2e`, `qtimageformats`, `qtsvg`, and all `patches/submodules/*` including `cmake`, `lib_base`, `lib_spellcheck`, `lib_ui`, `lib_webrtc`, `lib_webview`, `TooManyCooks`).
   - Entire `scripts/harmony/` build script suite and `make-app-icons.py`.

2. **Reconstructed verbatim from local session logs (2026-10-18 to 2026-11-16, commit `86d9514` + `CMakeLists.txt` fix)**:
   - Root `CMakeLists.txt` (`add_compile_definitions(Q_OS_OHOS)` under `DESKTOP_APP_OHOS`) and `Telegram/CMakeLists.txt`.
   - 14 of 15 `Telegram/SourceFiles/platform/ohos/*` modules (`file_save_ohos`, `file_share_ohos`, `file_utilities_ohos`, `lang_overrides_ohos`, `launcher_ohos`, `main_window_ohos`, `permissions_ohos`, `specific_ohos`, `stall_watch`, `tray_ohos`, `url_scheme_ohos`, `window_controls`, `window_drag`, plus `integration_ohos` / `current_geo_location_ohos`).
   - Business/UI integration: `settings_harmony.{cpp,h}`, `sharing_restrictions.{cpp,h}`, `window/main_window.cpp`, `core/file_utilities.cpp`, `dialogs/*`, `history/*`, `info/*`, `iv/*`, `lang/*`, `storage/*`, `tray.cpp`, `attach_bot_webview.cpp`, `window.style`, `lang.strings`.
   - 11 `docs/harmonyos-*.md` documentation files.

## Build System Status

The end-to-end build chain is **complete and self-consistent**:
- `./harmony.sh` dispatcher (`qt-init`, `submodule-patches`, `node-addon-api`, `runtime-deps`, `deps`, `qt`, `qt-addons`, `tdesktop`, `stage`, `hap-project`, `all`) matches `scripts/harmony/*` 1-to-1.
- All submodule, Qt, and third-party dependency patches and applier scripts are intact.
- Root `CMakeLists.txt`, `Telegram/CMakeLists.txt`, `harmonyos/entry/src/main/cpp/CMakeLists.txt`, and `hvigorfile.ts` are intact.
- Note: `harmonyos/build-profile.json5` has empty `signingConfigs: []` by design; configure signing via DevEco Studio or `hda` after cloning.

## Known Missing Items (from 2026-07-19 to 2026-08-16 local commits)

Only changes made between `fea8c36` (2026-07-18) and `7fae31a` (2026-08-16) that were not re-read in full during Oct–Nov 2026 are missing:

1. **HarmonyOS Native Notifications — C++ side (`65a808ef28`)**:
   - ArkTS & NAPI side (`PlatformBridge.ets`, `QAbility.ets`, `hello.cpp`, `index.d.ts`) is **intact**.
   - Missing C++ files (currently still at `fea8c36` stub level):
     - `Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp` & `.h` (also missing 4 small Oct–Nov follow-up edits)
     - `Telegram/SourceFiles/window/notifications_manager.cpp`
     - `Telegram/SourceFiles/settings/sections/settings_notifications.cpp`
   - Reference specs archived alongside this note for fast re-implementation:
     - `docs/harmonyos-notifications-rescue-about.md`
     - `docs/harmonyos-notifications-rescue-plan.md`

2. **OHAudio Capture — Telegram C++ side (`b4e32e130b`)**:
   - `patches/openal-soft/` and `patches/submodules/lib_webrtc/` are **intact**.
   - Missing: `Telegram/SourceFiles/media/audio/media_audio_capture.cpp` (~231 lines added for OHAudio capture).

3. **Media Viewer Stabilization (`7cc9346a6b`)**:
   - Missing: HarmonyOS-specific fixes in `Telegram/SourceFiles/media/view/`.

4. **Minor / Non-Functional Diagnostics (`dfaaccd09a`)**:
   - Startup timing log instrumentation in `core/launcher.cpp` / `sandbox.cpp` / `application.cpp` (if any was added outside `specific_ohos` / `harmonyos/`).
