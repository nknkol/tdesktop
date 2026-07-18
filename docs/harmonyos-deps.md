# Telegram Desktop 鸿蒙移植 — 编译依赖分析

> 2026-06-21

> Historical analysis. The current executable build chain is documented in
> `docs/harmonyos-build-chain.md`; use `./harmony.sh` and scripts under
> `scripts/harmony/` for actual builds.

## 一、Qt 模块

### 必须编译的 Qt 子模块

Telegram 使用 Qt Widgets 框架，需要以下 Qt 子模块（从 `qtbase`、`qtimageformats` 等仓库）：

| Qt 模块 | 用途 | OHOS 支持状态 |
|---------|------|-------------|
| **QtCore** | 事件循环、容器、IO、线程 | ✅ QPA 已适配 (`qohoseventdispatcher.cpp`) |
| **QtGui** | 字体、图像、OpenGL/Vulkan、剪贴板 | ✅ QPA 已适配（FontDB、Clipboard、EGL/Vulkan） |
| **QtWidgets** | 按钮、列表、对话框、主窗口 | ✅ 通过 QPA 渲染 |
| **QtSvg** | SVG 图标渲染 | ✅ 应可直接交叉编译 |
| **QtNetwork** | HTTPS 请求（需 OpenSSL） | ✅ 需 OpenSSL for OHOS |
| **QtOpenGL / QtOpenGLWidgets** | QOpenGLWidget（动画贴纸等） | ✅ EGL 后端已适配 |
| **QtDBus** | D-Bus IPC | ❌ **OHOS 无 D-Bus，需禁用** |
| **QtPrintSupport** | 打印 | ⚠️ 可能不需要，可禁用 |

### 不需要/需要禁用的 Qt 模块

| 模块 | 原因 |
|------|------|
| QtDBus | OHOS 使用分布式软总线，无 D-Bus |
| QtWayland | OHOS 用自己的 QPA，不需要 Wayland |
| QtWebEngine | Telegram 用独立 WebView（lib_webview），不用 QtWebEngine |
| QtMultimedia | Telegram 自己处理 WebRTC 音频 |

---

## 二、Telegram 自带（bundled）第三方库

这些库源码在 `Telegram/ThirdParty/` 目录中，会随 Telegram 一起编译：

| 库 | 类型 | OHOS 适配难度 |
|----|------|-------------|
| **GSL** | header-only | ✅ 无适配 |
| **range-v3** | header-only | ✅ 无适配 |
| **expected** | header-only | ✅ 无适配 |
| **rlottie** | C++ 源码 | ✅ 标准 C++，直接编译 |
| **xxHash** | C 源码 | ✅ 标准 C，直接编译 |
| **lz4** | C 源码 | ✅ 标准 C，直接编译 |
| **cmark-gfm** | C 源码 | ✅ 标准 C，直接编译 |
| **hunspell** | C++ 源码 | ✅ 标准 C++，拼写检查 fallback |
| **QR Code Generator** | C++ 源码 | ✅ 标准 C++，直接编译 |
| **MicroTeX** | C++ 源码 | ✅ 标准 C++，LaTeX 公式渲染 |
| **libprisma** | C++/OpenGL | ⚠️ 依赖 OpenGL，需验证 OHOS EGL |
| **cld3** | C++ 源码 | ✅ 标准 C++，语言检测 |
| **kcoreaddons** | C++/Qt 源码 | ⚠️ 部分依赖 QtDBus（OHOS 上需 `-DQT_NO_DBUS`） |
| **kimageformats** | C++/Qt 源码 | ✅ 图像格式插件，直接编译 |
| **tgcalls** | C++ 源码 | 🔴 **最复杂的依赖**，依赖 WebRTC + OpenSSL + FFmpeg |
| **fcitx5-qt** | Qt 输入法插件 | ❌ **OHOS 不需要**（QPA 自带输入法） |
| **nimf** | 输入法框架 | ❌ **OHOS 不需要** |
| **hime** | 输入法框架 | ❌ **OHOS 不需要** |
| **xdg-desktop-portal** | D-Bus XML | ❌ **OHOS 无 D-Bus，不需要** |

---

## 三、需要交叉编译的外部预编译库

这些库在普通桌面平台上是预编译好的 `.so`/`.dylib`/`.dll`，放在 `Libraries/` 目录。**对 OHOS 必须重新交叉编译**：

| 库 | 用途 | 交叉编译难度 | 备注 |
|----|------|------------|------|
| **OpenSSL** | TLS/HTTPS 加密 | ⭐⭐⭐ | 标准 C，musl 兼容。OHOS NDK 可能需要 `ohos.toolchain.cmake` 交叉编译 |
| **FFmpeg** | 音视频编解码 | ⭐⭐⭐⭐ | C + ASM。需配置 `--target-os=linux --arch=aarch64 --cross-prefix=...` |
| **OpenAL** | 音频输出 | ⭐⭐ | 标准 C，或可用 OHOS OHAudio 替代 |
| **zlib** | 压缩 | ⭐ | 标准 C。OHOS NDK sysroot 可能已包含，否则直接交叉编译 |
| **minizip** | ZIP 压缩 | ⭐ | 依赖 zlib，直接交叉编译 |
| **tg_owt** (WebRTC) | 语音/视频通话 | 🔴🔴🔴 | **最大难点**。Google WebRTC 库交叉编译极复杂 |

### 可选禁用（减少交叉编译负担）

| 库 | 禁用方式 | 影响 |
|----|---------|------|
| crash_reports | `-DDESKTOP_APP_DISABLE_CRASH_REPORTS=ON` | 无崩溃报告 |
| auto_updates | `-DDESKTOP_APP_DISABLE_AUTOUPDATE=ON` | 无自动更新（HAP 走应用商店） |
| WebRTC 音频 | lib_webrtc 的 audio 后端先空壳 | 语音通话暂不可用 |
| enchant | `-DDESKTOP_APP_USE_HUNSPELL_ONLY=ON` | 使用 bundled Hunspell |

---

## 四、平台特定依赖（对 OHOS 的处理）

| 依赖 | 原平台 | OHOS 处理 |
|------|--------|----------|
| **X11/XCB** (`libxcb`, `libxkbcommon`) | Linux | ❌ 不需要 — OHOS QPA 替代 |
| **Wayland** | Linux | ❌ 不需要 — OHOS QPA 替代 |
| **D-Bus / GLib** | Linux | ❌ 不需要 — OHOS 用分布式软总线 |
| **XDP Portals** | Linux | ❌ 不需要 |
| **ALSA / PulseAudio** | Linux | ❌ 替换为 OHOS OHAudio |
| **iconv** | macOS | ❌ macOS 专属，OHOS 用 musl 内置 |
| **breakpad / crashpad** | 各平台 | ❌ 暂时禁用崩溃报告 |
| **DirectX** | Windows | ❌ Windows 专属 |

---

## 五、编译依赖总览表

```
Telegram 鸿蒙移植编译依赖
│
├── 🔧 编译器/工具链
│   ├── Clang/LLVM (OHOS NDK 自带)       ✅ 已有
│   └── CMake 3.25+                       ✅ 已有
│
├── 📦 Qt 6.12/6.13（需从源码编译）
│   ├── qtbase (Core/Gui/Widgets/Network/OpenGL)  ⚠️ 需 OHOS 交叉编译
│   ├── qtsvg                                     ⚠️ 需 OHOS 交叉编译
│   ├── qtimageformats                            ⚠️ 需 OHOS 交叉编译
│   └── qttools (harmonydeployqt 用)              ⚠️ 宿主编译即可
│
├── 📚 外部预编译库（需 OHOS 交叉编译）
│   ├── OpenSSL                                   ⚠️ 交叉编译（中等难度）
│   ├── FFmpeg                                    ⚠️ 交叉编译（中高难度）
│   ├── OpenAL                                    ⚠️ 交叉编译（低难度）
│   ├── zlib                                      ⚠️ 交叉编译或 NDK 内置
│   ├── minizip                                   ⚠️ 交叉编译（依赖 zlib）
│   └── tg_owt (WebRTC)                           🔴 极难，建议 Phase 3 再做
│
├── 📁 Telegram bundled（自动随项目编译）
│   ├── rlottie, xxHash, lz4, cmark-gfm           ✅ 标准 C/C++
│   ├── hunspell (拼写检查)                        ✅ 标准 C++
│   ├── QR Code Generator                         ✅ 标准 C++
│   ├── MicroTeX (LaTeX)                          ✅ 标准 C++
│   ├── libprisma (OpenGL)                        ⚠️ 需验证 OHOS EGL
│   ├── cld3 (语言检测)                            ✅ 标准 C++
│   ├── kcoreaddons (需禁用 DBus 部分)             ⚠️ 加 -DQT_NO_DBUS
│   ├── GSL, range-v3, expected                   ✅ header-only
│   └── tgcalls (依赖 OpenSSL/FFmpeg/WebRTC)      🔴 核心依赖，Phase 2-3
│
└── ❌ 平台特定（OHOS 不需要）
    ├── X11/XCB, Wayland, D-Bus, GLib
    ├── fcitx5-qt, nimf, hime (输入法)
    ├── xdg-desktop-portal (D-Bus XML)
    └── iconv (musl 内置), breakpad (先禁用)
```

---

## 六、建议的编译顺序

```
Phase 0（验证工具链）：
  1. OHOS Clang hello-world 编译 + 运行
  2. zlib 交叉编译（最简单的 C 库，验证 OHOS NDK 工作）

Phase 1（Qt 编译 + 基础依赖）：
  3. OpenSSL 交叉编译（qtbase 的 QtNetwork 依赖它）
  4. qtbase 交叉编译（含 OHOS QPA）
  5. qtsvg + qtimageformats 交叉编译
  6. Telegram 编译（Bundled-only: 先禁掉 FFmpeg/OpenAL/tgcalls）

Phase 2（核心外部依赖）：
  7. FFmpeg 交叉编译
  8. OpenAL 交叉编译（或用 OHAudio stub）
  9. minizip 交叉编译
  10. Telegram 全量编译（含 lib_ffmpeg, lib_webrtc）

Phase 3（WebRTC 通话）：
  11. tg_owt (Google WebRTC) 交叉编译
  12. 语音/视频通话调试
```

---

## 七、禁掉非核心依赖的最小可行编译配置

首次编译时的 CMake 参数（最小依赖，只验证骨架）：

```bash
cmake -B out-harmony -S . \
  -DCMAKE_TOOLCHAIN_FILE="$OHOS_NDK_ROOT/build/cmake/ohos.toolchain.cmake" \
  -DOHOS_ARCH=arm64-v8a \
  -DQT_ROOT="$(pwd)/build-qt-ohos" \
  -DCMAKE_BUILD_TYPE=Debug \
  -DDESKTOP_APP_DISABLE_CRASH_REPORTS=ON \
  -DDESKTOP_APP_DISABLE_AUTOUPDATE=ON \
  -DDESKTOP_APP_USE_HUNSPELL_ONLY=ON \
  -DDESKTOP_APP_DISABLE_X11_INTEGRATION=ON \
  -DDESKTOP_APP_USE_PACKAGED=OFF \
  -GNinja
```

这些标志关闭了崩溃报告、自动更新、系统拼写检查、X11 集成，最大程度减少外部依赖。**加上 `platform/harmony/` stub 文件，目标是让 cmake 配置和链接先通过**，再逐步打开功能。
