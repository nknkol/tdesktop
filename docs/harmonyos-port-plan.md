# Telegram Desktop 鸿蒙 PC 移植方案

> 2026-06-21 | v3 — Qt 自举编译已通过，进入下一步

> Historical plan. The current executable build chain is documented in
> `docs/harmonyos-build-chain.md`; use `./harmony.sh` and scripts under
> `scripts/harmony/` for actual builds.

---

## 〇、与 OpenWarp 移植的架构对比

| 维度 | OpenWarp | Telegram Desktop | 影响 |
|------|----------|-----------------|------|
| **语言** | Rust | C++ (C++17) | 编译工具链类似（Clang/LLVM） |
| **UI 框架** | 自研 WarpUI (wgpu GLES) | Qt 6.12 Widgets | 窗口/渲染由 Qt QPA 托管 |
| **图形** | XComponent + OH_NativeWindow → wgpu | Qt RHI → EGL/Vulkan | Qt QPA 已封装 |
| **桥接架构** | ArkTS → N-API → bridge.so → core.so | Qt QPA 直接调用 OHOS NDK API | 更简单，单一可执行文件 |
| **平台抽象** | `crates/warpui/src/platform/ohos/` | `Telegram/SourceFiles/platform/harmony/` + 5 个 lib 层 | 模式相同，规模更大 |
| **构建** | build-openwarp.sh + build-ohos.sh | CMake + OHOS NDK toolchain | CMake + Qt 自己管理 |
| **HAP 壳** | 手动维护 MyApplication/ (ArkTS + N-API + hvigor) | **harmonydeployqt 自动生成** ✅ | 不需要手写 ArkTS |
| **系统托盘** | 不涉及 | **QSystemTrayIcon ✅（Qt QPA 已实现）** | 开箱即用 |
| **文件对话框** | 不涉及 | **QFileDialog ✅（Qt QPA 已实现）** | 开箱即用 |
| **剪贴板** | 手动适配 OH_Pasteboard | **QClipboard ✅（Qt QPA 已实现）** | 开箱即用 |
| **输入法** | 手动适配 Native C API | **QPlatformInputContext ✅（Qt QPA 已实现）** | 开箱即用 |
| **暗色模式** | 不涉及 | **QPlatformTheme::colorScheme() ✅（Qt QPA 已实现）** | 开箱即用 |

**核心差异**：Telegram 获益于 Qt QPA 的大量预适配，移植工作量主要集中在本项目自身的平台抽象层（约 30-50 个接口），而 OpenWarp 需要从零搭建渲染/输入/窗口/IME/DPI 全链路。另外，OpenWarp 需要手动维护 ArkTS HAP 壳（`MyApplication/`），Telegram 的 HAP 壳由 `harmonydeployqt` 自动从模板生成。

---

## 〇·B、Qt 6 预编译状态

**当前无预编译二进制。** Qt 6.12/6.13 的 OHOS 支持处于 alpha 阶段：

- Qt Company 官方未发布 OHOS 预编译包（`doc.qt.io/qt-6/supported-platforms.html` 未列出 OHOS）
- GitHub Release 无 OHOS 二进制
- 官方发布会宣布"Qt 6.12 开始支持鸿蒙"，但目前需从源码编译

**需要从源码编译 Qt for OHOS**，类似 OpenWarp 需要编译 bash 的静态链接版本。

### API Level 兼容性

| 门控 | 值 | 说明 |
|------|-----|------|
| 最低运行时 API | **20** | `qohosjsmain.cpp:102` — 低于 20 直接 `FatalError` 退出 |
| 轴事件/拖拽增强 | ≥22 | `#if OH_CURRENT_API_VERSION >= 22` 编译时门控 |
| 系统托盘 tooltip | ≥22 | 运行时检查 `>= 22` 才启用 |
| 自动创建空文件 | ≥23 | 运行时优雅降级 |

**你的环境（IDE API 22 + 设备 API 23）完全可用**：
- 用 API 22 SDK 编译 → `OH_CURRENT_API_VERSION=22` → API 23 特性编译时跳过，不影响核心功能
- 设备是 API 23 → 运行时 `>= 20` 检查通过 → 正常运行
- 不需要 CLI 打包，DevEco Studio 可以直接用

### 6.12 vs 6.13 & 自举关键

本地 `qtbase` 是 `dev` 分支（6.13.0 alpha1），使用 `build-qt-harmony.sh` 自举编译已通过 ✅。

Qt 对 OHOS 是完备支持的，但没有原生 OHOS-host 构建路径。自举思路：用 `uname-is-linux` 伪装 Linux 宿主，但编译的仍然是 OHOS 版 Qt。两步走：

1. **Step 1** — `uname-is-linux` 伪装 Linux + `QT_QMAKE_TARGET_MKSPEC` 原生编译 OHOS 宿主 Qt（提供 moc/rcc/uic）
2. **Step 2** — 用宿主 Qt 工具 `-DQT_HOST_PATH` 交叉编译 OHOS 版 Qt（含完整 QPA 插件）

基于 `qtbase/src/plugins/platforms/ohos/` 实地验证（94 个源文件，约 800K+ 代码）：

| 子系统 | Qt QPA 实现 | 对应 Telegram 受益 |
|--------|------------|-------------------|
| 窗口创建/大小/全屏 | `QOhosPlatformWindow` (~25K 行 C++) | `DefaultWindowHelper` 直接可用 |
| 软件渲染后端 | `QOhosPlatformBackingStore` (~16K 行) | `QWidget::paintEvent` 可用 |
| OpenGL 渲染 | `QOhosEGLPlatformContext` + GL backing store | Qt RHI EGL 后端 |
| Vulkan 渲染 | `QOhosPlatformVulkanInstance` (加载 `libvulkan`) | Qt RHI Vulkan 后端 |
| 剪贴板 | `QOhosPlatformClipboard` (~3.8K 行) | `QClipboard` 直接可用 |
| 拖放 | `QOhosPlatformDrag` (~3.9K 行) | `QDrag` 直接可用 |
| 文件对话框 | `QOhosPlatformFileDialogHelper` (~10K 行) | `QFileDialog` 直接可用 |
| 系统托盘 | `QOhosSystemTrayIcon` (**~17K 行**) | `QSystemTrayIcon` 直接可用 |
| 输入法 | `QOhosInputContext` (~26K 行) + `QOhosInputMethodEventHandler` (~28K 行) | `QInputMethod` 直接可用 |
| 暗色/亮色主题 | `QOhosPlatformTheme` (~38K 行，含完整 Light/Dark 调色板) | `QStyleHints::colorScheme()` 直接可用 |
| URL 打开 | `QOhosPlatformServices::openUrl()` | `QDesktopServices` 直接可用 |
| 字体 | `QOhosPlatformFontDatabase` (~9K 行) | `QFont` 直接可用 |
| 屏幕/DPI | `QOhosPlatformScreen` (~14.5K 行) + `QOhosScreenManager` | `QScreen` API 直接可用 |
| 权限管理 | `QOhosAppPermissions` (~10.5K 行) | `QPermissions` API 直接可用 |
| ArkUI 嵌入 | `QXComponent` 渲染导出 | Qt 窗口可嵌入 ArkUI 容器 |
| 事件分发 | `QOhosEventDispatcher` | Qt 事件循环可用 |
| 浮窗/PIP | `QOhosFloatingWindow` (~17.6K 行) | 浮窗能力可用 |
| 分享 | `QOhosShareKit` (~11K 行) | 系统分享可用 |
| 部署工具 | `harmonydeployqt` | HAP 打包可用 |

**结论**：Telegram 所有通过标准 Qt API（窗口/渲染/输入/剪贴板/文件对话框/托盘/字体/主题/屏幕/URL/拖放）实现的功能在 OHOS 上已有 QPA 后端，**不需要写一行 OHOS 原生代码**。

---

## 二、需要手动实现的平台抽象接口（分类评估）

基于 `openwarp-ohos` 的经验，对 Telegram 的 `platform/` 抽象层做分类：

### A 类：Qt QPA 已覆盖 → 薄封装即可（~10 个接口）

| 接口 | 实现策略 | 估时 |
|------|---------|------|
| `SetApplicationIcon` | `QApplication::setWindowIcon(icon)` | 5 min |
| `DefaultApplicationIcon` / `ApplicationIconName` | 同 Linux 逻辑 | 5 min |
| `SingleInstanceLocalServerName` | QLocalServer | 1 h |
| `IsDarkMode` (Qt < 6.5) | Qt 6.12 自带 `colorScheme()`，可直接返回 | 5 min |
| `TrayIconSupported` | `QSystemTrayIcon::isSystemTrayAvailable()` | 5 min |
| `SkipTaskbarSupported` | 返回 `false`（鸿蒙无此概念） | 5 min |
| `AutostartSupported` / `AutostartToggle` | 需鸿蒙 Ability 自启 API（调研后决定） | 4 h |
| `GetPermissionStatus` / `RequestPermission` | Qt QPA 权限层已封装 | 2 h |
| `OpenSystemSettings` / `OpenSystemSettingsForPermission` | 鸿蒙 Setting URI | 2 h |
| `Platform::start()` / `Platform::finish()` | 设置 desktopFileName、初始化日志 | 2 h |

### B 类：需调鸿蒙原生 API（~5 个接口）

| 接口 | OpenWarp 类似经验 | 实施方案 | 估时 |
|------|-----------------|---------|------|
| **Notifications** | 在线原生通知已实现 | C++ 经 entry N-API 桥接 Notification Kit；离线 Push Kit 待实现 | 真机矩阵待验 |
| **WebView** | 未涉及 | ArkWeb C-API 嵌入，或先返回空 | 1-2 周 |
| **Global Shortcuts** | 未涉及 | 鸿蒙输入事件拦截，或先返回空 | 3-5 天 |
| **System Media Controls** | 未涉及 | 鸿蒙 AVSession API，或先返回空 | 3-5 天 |
| **WebRTC Audio** | 不适用（OpenWarp 是终端） | OH_Audio 框架或 OHAudio | 1-2 周 |

### C 类：可用标准 C++/POSIX 实现（~10 个接口）

| 接口 | 策略 | 估时 |
|------|------|------|
| `base::Platform::ShowInFolder` | Qt 标准路径 + `openUrl` | 1 h |
| `base::Platform::CurrentExecutablePath` | OHOS `proc/self/exe` 或 Qt API | 1 h |
| `base::Platform::DeleteDirectory` | 标准 C++ 文件操作 | 2 h |
| `base::Platform::RenameWithOverwrite` | `QFile::rename` | 1 h |
| `base::Platform::FlushFileData` | `fflush` / `fsync` | 1 h |
| `base::Platform::FileNameFromUserString` | 同 Linux（musl 兼容） | 1 h |
| `Platform::DeviceModelPretty` / `SystemVersionPretty` | 固定返回值或 OHOS 系统 API | 2 h |
| `Platform::File::UnsafeOpenUrl` | `QDesktopServices::openUrl()` | 30 min |
| `Platform::ExecutablePathForShortcuts` | 同 Linux 逻辑 | 1 h |
| `base::Platform::LastUserInputTime` | EPoll/timer 或返回 0 | 2 h |

### D 类：先 no-op / fallback（~15 个接口）

| 接口 | 原因 | 后续优先级 |
|------|------|----------|
| `base::Platform::BlockPowerSave/UnblockPowerSave` | 非核心 | P2 |
| `base::Platform::SwitchKeyboardLayoutToEnglish` | 非核心 | P3 |
| `base::Platform::Haptic` | 非核心 | P3 |
| `base::Platform::RegisterUrlScheme` / `CheckUrlScheme` | 调试阶段可手动配置 | P2 |
| `Platform::LaunchMaps` | 功能性但不常用 | P2 |
| `Platform::WebAuthn` | 先返回不支持 | P2 |
| `Platform::TranslateProvider` | 先返回空 | P3 |
| `Platform::TextRecognition` | 先返回空 | P3 |
| `Platform::CurrentGeoLocation` | 先返回空 | P3 |
| `Platform::FileBookmark` | macOS 专属，OHOS 不需要 | 无需实现 |
| `Platform::OverlayWidgetHelper` | 如果 QPA 窗口管理正常可跳过 | P2 |
| `Platform::WindowTitle` (Preview) | 如果 QPA 用系统标题栏可跳过 | P2 |
| `spellcheck::Platform::Spellchecker` | 用 bundled Hunspell fallback | P3 |

---

## 三、分阶段移植路线图

### Phase 0：编译工具链验证（2-3 天）

- [ ] 配置 OHOS CMake toolchain（指向 `ohos.toolchain.cmake`）
- [ ] `cmake/options.cmake` 添加 `elseif (HARMONY)` 分支，避免 `FATAL_ERROR`
- [ ] 创建 `cmake/options_harmony.cmake`（基于 `options_linux.cmake` 裁剪，去掉 X11/DBus/GLib 依赖）
- [ ] 在 6 个库层创建最小 `platform/harmony/` 目录和 stub 文件
- [ ] 在 30+ 个头文件添加 `#elif defined Q_OS_HARMONY`（或 `#elif defined OHOS`）
- [ ] 修复编译错误 → 链接通过

**验证标准**：`cmake --build` 成功，即使功能全空。

> **OpenWarp 经验**：此阶段关键决策——OHOS CMake target 是 `OHOS`（Qt CMake 变量），需要确认 Telegram 现有的 `if (LINUX)` 检查是否会误匹配。Qt 的 toolchain 会设置 `OHOS=TRUE`，不会设置 `LINUX=TRUE`。

---

### Phase 1：窗口 + 渲染跑通（3-5 天）

**目标**：Telegram 启动、登录界面可见

- [ ] **MainWindow**（`platform/harmony/main_window_harmony.cpp`）：基于 `QMainWindow`，去掉 Linux 的全局菜单栏、Unity 计数器
- [ ] **Launcher**（`platform/harmony/launcher_harmony.cpp`）：简化 Linux 版，去掉 `psCheckLocalSocket` POSIX 依赖，用 QLocalServer
- [ ] **Integration**（`platform/harmony/integration_harmony.cpp`）：创建最小 Integration 实例
- [ ] **Specific**（`platform/harmony/specific_harmony.cpp`）：实现 `start()`/`finish()`/`SetApplicationIcon()`
- [ ] **Platform Info**（`base/platform/harmony/base_info_harmony.cpp`）：返回 `IsLinux()=false`，设备型号/系统版本
- [ ] **File Utilities**（`base/platform/harmony/base_file_utilities_harmony.cpp`）：`ShowInFolder`/路径函数
- [ ] **Window Helper**（`lib_ui/ui/platform/harmony/`）：验证 `DefaultWindowHelper` 是否可用；如不可用，创建最小 `HarmonyWindowHelper`

**验证标准**：Telegram 启动，登录界面完整显示，无 crash。

---

### Phase 2：核心交互可用（5-7 天）

**目标**：能登录、收发消息、基本功能可用

- [ ] **托盘**（`platform/harmony/tray_harmony.cpp`）：基于 `QSystemTrayIcon`，参考 Linux 版去掉 D-Bus 部分
- [x] **在线通知**（`platform/ohos/notifications_manager_ohos.cpp` + entry bridge）：Notification Kit 发布、清理、权限、点击/动作、声音、头像和角标已接入
- [ ] **离线通知**：设计并接入 Push Kit 与服务端推送链路
- [ ] **文件对话框**（`platform/harmony/file_utilities_harmony.cpp`）：基于 QFileDialog
- [x] **权限**（`platform/ohos/specific_ohos.cpp`）：麦克风/摄像头使用 Qt
  `QPermission`，显式权限设置跳转使用 entry 平台桥
- [ ] **URL 打开**（`base/platform/harmony/`）：`openUrl()` 通过 QPA Services
- [ ] **媒体控制**（`base/platform/harmony/base_system_media_controls_harmony.cpp`）：音频电平回调或先空

**验证标准**：能登录账号、发送/接收消息、通知弹出、托盘图标显示。

---

### Phase 3：WebView + WebRTC + 全局快捷键（1-2 周）

**目标**：内嵌浏览器和语音通话可用

- [ ] **WebView**（`lib_webview/webview/platform/harmony/`）：调研 ArkWeb C-API 可行性
  - 备选方案：先返回空壳，OAuth 登录改用外部浏览器
- [ ] **WebRTC 音频**（`lib_webrtc/webrtc/platform/harmony/`）：调研 OH_Audio/OHAudio 框架
  - 备选方案：先空壳，语音通话降级
- [ ] **全局快捷键**（`base/platform/harmony/base_global_shortcuts_harmony.cpp`）：先返回不支持
- [ ] **自启动**（`specific_harmony.cpp` `AutostartToggle`）：调研鸿蒙 Ability 自启

**验证标准**：内嵌浏览器可用（至少 OAuth 登录能走通），语音通话能采集/播放音频。

---

### Phase 4：打磨 + 部署（1-2 周）

**目标**：性能优化、体积控制、HAP 打包

- [ ] **core 体积优化**：Qt 静态链接 + LTO
- [ ] **harmonydeployqt 集成**：验证 HAP 壳自动生成 + hvigorw 构建
- [ ] **构建脚本**（`build-harmony.sh`）：一键编译 + 签名 + 推送
- [ ] **字体**：确保中文字体正常（鸿蒙系统字体路径）
- [ ] **日志**：适配鸿蒙日志系统（hilog 或文件日志）
- [ ] **崩溃上报**：适配鸿蒙崩溃机制
- [ ] **全面测试**：核心链路 e2e 测试

**总工期**：约 **4-6 周**（1 人全职），显著短于 OpenWarp（OpenWarp 花了约 8-10 周，因为需要从零搭建渲染/输入/IME/剪贴板全链路）。

---

## 四、踩坑预判（借鉴 OpenWarp 经验）

| 坑 | OpenWarp 现象 | Telegram 预判 | 对策 |
|----|-------------|-------------|------|
| **HAP 沙箱路径** | `/dev/fd/N` exec 后不可读；`<()` process substitution 失败 | `QLocalServer` socket 路径、`QStandardPaths` 返回值可能不对 | 提前验证 `QStandardPaths::writableLocation()` 在 HAP 沙箱下的实际路径 |
| **vp vs 物理像素** | 鼠标坐标是 vp，需 × DPR 转换 | Qt QPA 应已处理（`QOhosPlatformScreen` 有 DPI 管理），但需验证 | 启动时打印 `QScreen::geometry()` 和 `QScreen::physicalSize()` 对比 |
| **多窗口资源** | drop 一个窗口的 wgpu Resources 导致其他窗口黑屏 | Qt QPA 应已处理，但 Qt Widgets 多窗口在 OHOS 可能有问题 | 先单窗口测，再测多窗口（设置/联系人/聊天窗口） |
| **静态链接体积** | core .so 700MB → 目标 <100MB | Qt 静态链接 + Telegram 本身会导致大体积 | 启用 LTO + `-Os` + strip |
| **字体加载** | 首帧阻塞（字体加载完成前不渲染） | Qt 字体数据库应异步加载 | 验证 `QFontDatabase` 在 OHOS 的行为 |
| **IME 候选窗** | 需手动追踪光标坐标推送 | Qt QPA `QOhosInputContext` 已实现 | 应直接可用 |
| **DBus/GLib 依赖** | `libdbus-sys` 编译失败，OHOS 无 dbus | Linux 平台代码大量依赖 DBus + GLib | harmony/ 目录必须完全替换，不能从 linux/ 直接 #include |
| **IPC** | 多线程事件在 IPC 线程调用 N-API 导致崩溃 → 改为入队 | Qt 事件循环在主线程，QPA 应已处理 | 验证 `QOhosEventDispatcher` 的线程安全性 |

---

## 五、构建系统

### 5.1 CMake 适配

参考 Qt 自己的 CMake 集成方案（`qtbase/cmake/QtAutoDetectHelpers.cmake` line 198-294）：

```cmake
# cmake/options.cmake 修改
if (WIN32)
    include(cmake/options_win.cmake)
elseif (APPLE)
    include(cmake/options_mac.cmake)
elseif (LINUX)
    include(cmake/options_linux.cmake)
elseif (OHOS)                              # 新增
    include(cmake/options_harmony.cmake)    # 新增
else()
    message(FATAL_ERROR "Unknown platform type")
endif()
```

`cmake/options_harmony.cmake` 参考 `options_linux.cmake`，去除：
- X11/Wayland 链接标志
- GLib/DBus 依赖
- `-pthread`（OHOS 工具链自动处理）
- `DESKTOP_APP_DISABLE_X11_INTEGRATION` 选项
- XDP/D-Bus 相关库链接

### 5.2 编译命令（预期）

```bash
# 完整构建
cmake -B out-harmony \
  -DCMAKE_TOOLCHAIN_FILE="$OHOS_NDK_ROOT/build/cmake/ohos.toolchain.cmake" \
  -DOHOS_ARCH=arm64-v8a \
  -DOHOS_PLATFORM=OHOS \
  -DOHOS_STL=c++_shared \
  -DQT_ROOT=$OHOS_QT6_PATH \
  -DCMAKE_BUILD_TYPE=Debug \
  -GNinja
cmake --build out-harmony --target Telegram

# 打包（使用 harmonydeployqt）
harmonydeployqt --hap Telegram.hap
```

### 5.3 HAP 打包（harmonydeployqt 自动生成壳）

**HAP 壳由 Qt 自动生成，不需要手写。** `harmonydeployqt` 的工作流程（源码 `qtbase/src/tools/harmonydeployqt/main.cpp`）：

1. **复制模板**：从 `share/qt6/src/harmonyos/templates/` 复制 HAP 项目骨架（含 `AppScope/`、`entry/`、`build-profile.json5`、ArkTS EntryAbility 等）
2. **定制模板**：注入 app name、bundle name、icon、权限、SDK 版本到 `module.json5` / `build-profile.json5`
3. **复制二进制**：将编译好的 `Telegram` 可执行文件 + Qt `.so` 库 + 插件复制到 `entry/libs/<arch>/`
4. **调用 hvigorw**：执行 `hvigorw assembleHap` 构建 `.hap`
5. **签名**：可选签名

这与 OpenWarp 的根本区别：OpenWarp 是 Rust 项目，没有 Qt deploy 工具，必须手动维护 `MyApplication/` 目录（ArkTS EntryAbility + N-API 桥接 + hvigor 配置）。Telegram 作为 Qt 应用，全部由 `harmonydeployqt` 自动化。

### 5.4 完整构建流程

```bash
# === 前置：编译 Qt for OHOS（首次；后续复用 build-qt-ohos/） ===
cmake -B build-qt-ohos -S qtbase \
  -DCMAKE_TOOLCHAIN_FILE="$OHOS_NDK_ROOT/build/cmake/ohos.toolchain.cmake" \
  -DOHOS_ARCH=arm64-v8a \
  -DOHOS_STL=c++_shared \
  -DCMAKE_BUILD_TYPE=Release \
  -DQT_BUILD_EXAMPLES=OFF -DQT_BUILD_TESTS=OFF -GNinja
cmake --build build-qt-ohos --parallel

# === Step 1: 编译 Telegram ===
cmake -B out-harmony -S . \
  -DCMAKE_TOOLCHAIN_FILE="$OHOS_NDK_ROOT/build/cmake/ohos.toolchain.cmake" \
  -DOHOS_ARCH=arm64-v8a \
  -DQT_ROOT="$(pwd)/build-qt-ohos" \
  -DCMAKE_BUILD_TYPE=Debug -GNinja
cmake --build out-harmony --target Telegram

# === Step 2: 打包 HAP（harmonydeployqt 自动生成壳） ===
harmonydeployqt --input out-harmony/Telegram --output build-harmony/hap
```

---

## 六、文件结构

移植新增/修改的文件（约 55 个文件）：

```
Telegram/
├── cmake/
│   ├── options.cmake                      # [修改] 添加 elseif(OHOS) 分支
│   ├── options_harmony.cmake              # [新增] 鸿蒙编译选项
│   └── variables.cmake                    # [修改] OHOS libs_loc 路径
│
├── CMakeLists.txt                         # [修改] 添加 harmony/ 源文件列表
│
├── SourceFiles/platform/
│   ├── platform_specific.h                # [修改] 添加 #elif defined Q_OS_HARMONY
│   ├── platform_integration.h/cpp         # [修改] 添加 #elif
│   ├── platform_main_window.h             # [修改] 添加 #elif
│   ├── platform_notifications_manager.h   # [修改] 添加 #elif
│   ├── platform_file_utilities.h          # [修改] 添加 #elif
│   ├── platform_launcher.h                # [修改] 添加 #elif
│   ├── platform_tray.h                    # [修改] 添加 #elif
│   ├── platform_overlay_widget.h          # [修改] 添加 #elif
│   ├── platform_window_title.h            # [修改] 添加 #elif
│   ├── ... (其他 platform_*.h)            # [修改] 添加 #elif
│   └── harmony/                           # [新增]
│       ├── specific_harmony.cpp
│       ├── specific_harmony.h
│       ├── integration_harmony.cpp
│       ├── integration_harmony.h
│       ├── main_window_harmony.cpp
│       ├── main_window_harmony.h
│       ├── launcher_harmony.cpp
│       ├── launcher_harmony.h
│       ├── notifications_manager_harmony.cpp
│       ├── notifications_manager_harmony.h
│       ├── tray_harmony.cpp
│       ├── tray_harmony.h
│       ├── file_utilities_harmony.cpp
│       ├── file_utilities_harmony.h
│       ├── overlay_widget_harmony.h
│       ├── webauthn_harmony.cpp
│       ├── translate_provider_harmony.cpp
│       ├── translate_provider_harmony.h
│       ├── current_geo_location_harmony.cpp
│       ├── current_geo_location_harmony.h
│       ├── text_recognition_harmony.h
│       └── window_title_harmony.cpp
│
├── lib_base/base/platform/
│   ├── base_platform_info.h               # [修改] 添加 #elif
│   ├── base_platform_file_utilities.h     # [修改] 添加 #elif
│   ├── ... (其他 base_platform_*.h)       # [修改] 添加 #elif
│   └── harmony/                           # [新增]
│       ├── base_info_harmony.cpp
│       ├── base_info_harmony.h
│       ├── base_file_utilities_harmony.cpp
│       ├── base_file_utilities_harmony.h
│       ├── base_process_harmony.cpp
│       ├── base_process_harmony.h
│       ├── base_power_save_blocker_harmony.cpp
│       ├── base_power_save_blocker_harmony.h
│       ├── base_network_reachability_harmony.cpp
│       ├── base_global_shortcuts_harmony.cpp
│       ├── base_global_shortcuts_harmony.h
│       ├── base_system_media_controls_harmony.cpp
│       ├── base_url_scheme_harmony.cpp
│       ├── base_url_scheme_harmony.h
│       ├── base_last_input_harmony.cpp
│       ├── base_last_input_harmony.h
│       ├── base_layout_switch_harmony.cpp
│       ├── base_layout_switch_harmony.h
│       ├── base_haptic_harmony.cpp
│       ├── base_haptic_harmony.h
│       ├── base_system_unlock_harmony.cpp
│       ├── base_system_unlock_harmony.h
│       ├── base_battery_saving_harmony.cpp
│       ├── base_battery_saving_harmony.h
│       ├── base_screen_reader_state_harmony.cpp
│       └── base_screen_reader_state_harmony.h
│
├── lib_base/CMakeLists.txt                # [修改] 添加 harmony/ 源文件
│
├── lib_ui/ui/platform/
│   ├── ui_platform_window.h              # [修改] 添加 #elif
│   ├── ui_platform_window_title.h        # [修改] 添加 #elif
│   ├── ui_platform_utility.h             # [修改] 添加 #elif
│   └── harmony/                          # [新增]
│       ├── ui_window_harmony.cpp
│       ├── ui_window_harmony.h
│       ├── ui_window_title_harmony.cpp
│       ├── ui_window_title_harmony.h
│       ├── ui_utility_harmony.cpp
│       └── ui_utility_harmony.h
│
├── lib_ui/CMakeLists.txt                  # [修改] 添加 harmony/ 源文件
│
├── lib_webview/webview/platform/
│   └── harmony/                           # [新增]
│       ├── webview_harmony.cpp           # ArkWeb 后端（或先空壳）
│       └── webview_harmony.h
│
├── lib_webrtc/webrtc/platform/
│   └── harmony/                           # [新增]
│       ├── environment_harmony.cpp
│       ├── environment_harmony.h
│       ├── loopback_adm_harmony.cpp
│       ├── loopback_adm_harmony.h
│       ├── loopback_capture_harmony.cpp
│       ├── loopback_capture_harmony.h
│       ├── system_audio_capture_harmony.cpp
│       └── system_audio_capture_harmony.h
│
└── lib_spellcheck/spellcheck/platform/
    └── harmony/                           # [新增]
        ├── spellcheck_harmony.cpp         # bundled Hunspell fallback
        ├── spellcheck_harmony.h
        ├── language_harmony.cpp
        └── language_harmony.h
```

---

## 七、与上游（Telegram Desktop master）合并策略

移植完成后与 Telegram Desktop 上游的合并相对简单——因为所有 ohos 代码都在新增的 `platform/harmony/` 目录和 `#elif defined Q_OS_HARMONY` 门控中，不影响其他平台：

### 7.1 完全独立的部分（冲突概率 0%）

| 路径 | 说明 |
|------|------|
| `Telegram/SourceFiles/platform/harmony/**` | 全新目录 |
| `Telegram/lib_base/base/platform/harmony/**` | 全新目录 |
| `Telegram/lib_ui/ui/platform/harmony/**` | 全新目录 |
| `Telegram/lib_webview/webview/platform/harmony/**` | 全新目录 |
| `Telegram/lib_webrtc/webrtc/platform/harmony/**` | 全新目录 |
| `Telegram/lib_spellcheck/spellcheck/platform/harmony/**` | 全新目录 |
| `Telegram/cmake/options_harmony.cmake` | 全新文件 |

### 7.2 嵌入式修改（sync 时需手工处理）

| 文件 | 修改内容 | 冲突风险 |
|------|---------|---------|
| `cmake/options.cmake` | 在 `elseif (LINUX)` 和 `else()` 之间加 `elseif (OHOS)` | **低** — 上游极少改此处 |
| `cmake/variables.cmake` | OHOS 平台变量、libs_loc 路径 | **低** |
| `Telegram/CMakeLists.txt` | 源文件列表加 harmony/ 条目 | **中** — 上游持续加新文件 |
| `lib_base/CMakeLists.txt` | 源文件列表加 harmony/ 条目 | **中** |
| `lib_ui/CMakeLists.txt` | 源文件列表加 harmony/ 条目 | **中** |
| `cmake/td_ui.cmake` | 源文件列表加 harmony/ 条目 | **中** |
| 30+ 个 `platform_*.h` 头文件 | `#elif` 分发加一行 | **极低** — 上游极少改宏分发行 |

### 7.3 合并流程

```bash
# 1. fetch 上游
git fetch upstream master

# 2. merge（大部分自动解决）
git merge upstream/master

# 3. 对于 CMakeLists.txt 源文件列表冲突：
#    - 保留我们的 harmony/ 条目
#    - 吸收上游新增的其他文件

# 4. 对于 options.cmake 冲突：
#    - 保留我们的 elseif(OHOS) 分支
#    - 吸收上游对其他分支的修改

# 5. 验证编译
cmake --build out-harmony --target Telegram
```

---

## 八、进度计划

| 阶段 | 时间 | 可交付成果 | 验证标准 |
|------|------|----------|---------|
| **Phase 0** | 第 1 周（3-5 天） | 编译工具链 + stub 文件 | `cmake --build` 成功 |
| **Phase 1** | 第 1-2 周（5 天） | 窗口 + 渲染 + 登录界面 | Telegram 启动可见 |
| **Phase 2** | 第 2-3 周（7 天） | 托盘 + 通知 + 消息 | 能登录、收发消息 |
| **Phase 3** | 第 3-5 周（10 天） | WebView + WebRTC + 全局快捷键 | 浏览器/通话可用 |
| **Phase 4** | 第 5-6 周（10 天） | 体积优化 + 部署 + 测试 | HAP 可部署使用 |
| **总计** | **约 5-6 周** | 功能完整的 Telegram HAP | — |

> **对比**：OpenWarp 移植约 8-10 周 + 持续维护。Telegram 得益于 Qt QPA 的大量预适配减少了约 40% 工作量。

---

## 九、风险矩阵

| 风险 | 概率 | 影响 | 缓解 |
|------|------|------|------|
| Qt QPA 在复杂 Widget 场景有 bug | 中 | 高 | Phase 1 尽快验证 DefaultWindowHelper |
| ArkWeb C-API 不成熟 | 高 | 中 | 备选：OAuth 走外部浏览器 |
| WebRTC 音频采集在 OHOS 不可用 | 中 | 中 | 备选：先空壳，通话降级 |
| HAP 沙箱限制文件路径 | 中 | 中 | 提前用 `QStandardPaths` 做路径探测 |
| 上游 merge 冲突频繁 | 低 | 低 | 冲突集中在 CMakeLists.txt，手工解决成本低 |
| 静态链接体积巨大 | 中 | 中 | LTO + -Os + strip，目标 <200MB |

---

## 十、编译脚本与依赖

### 编译脚本

`build-telegram-harmony.sh` — 一键编译脚本，分 5 个 Phase：

```bash
# 全量编译 + 打包
./build-telegram-harmony.sh

# 分阶段执行
./build-telegram-harmony.sh --phase=0    # 仅环境检查
./build-telegram-harmony.sh --phase=2    # 环境 + 依赖 + Qt
./build-telegram-harmony.sh --phase=3    # 编译 Telegram (不含打包)

# 快速迭代（已有 Qt 和依赖）
./build-telegram-harmony.sh --skip-qt --skip-deps --phase=3

# 完整选项
./build-telegram-harmony.sh --debug --clean --sign --skip-deps -j8
```

### 依赖清单

详见 `docs/harmonyos-deps.md`。简要：

| 类别 | 内容 | 状态 |
|------|------|------|
| Qt 子模块 | qtbase, qtsvg, qtimageformats | 需 OHOS 交叉编译 |
| 外部库 | OpenSSL, zlib, FFmpeg, OpenAL, minizip | 需交叉编译 |
| Bundled | rlottie, xxHash, hunspell 等 15+ 库 | 随项目自动编译 |
| 平台特定 | X11, Wayland, D-Bus, GLib, fcitx5 | ❌ OHOS 不需要 |

首次编译建议先用最小配置：禁用崩溃报告、自动更新、X11，拼写检查用 bundled Hunspell，FFmpeg/OpenAL 先 stub。

## 十一、第一步行动清单

- [x] 1. 设置环境变量 `OHOS_SDK_HOME` + `DEVECO_STUDIO_HOME`
- [x] 2. 运行 `./build-qt-harmony.sh` 编译 Qt（**已通过** ✅）
- [ ] 3. 验证 `build-qt-ohos/plugins/platforms/libqohos.so` 存在
- [ ] 4. 用编译好的 Qt 写 hello-world 验证 QPA 窗口/输入/托盘
- [ ] 5. 创建 `platform/harmony/` stub 文件 + 改 `cmake/options.cmake`
- [ ] 6. 编译 Telegram Desktop（先搭骨架，再逐步补全）
