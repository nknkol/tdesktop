# HarmonyOS 暂时屏蔽功能 TODO

这份清单记录为了先跑通 HarmonyOS 编译、打包、启动而使用 stub、关闭构建开关或降级实现的功能。已验证正常的登录、窗口缩放/最大化、输入法、网络请求、图片显示、字体不列入待修。

## P0: 影响核心体验

- [x] WebRTC 音频设备模块：OHOS 走 OpenAL 设备枚举 + OHAudio 采集，语音/视频通话已在真机验证。
  - 来源：`patches/submodules/lib_webrtc/0001-add-ohos-webrtc-platform-stub.patch`
  - 说明：设备热插拔、蓝牙切换和前后摄像头切换仍缺系统性回归。

- [ ] WebRTC 屏幕/窗口采集：当前 `desktopCaptureAllowed()` 返回 `false`，系统音频/桌面采集 Linux 实现也被移除。
  - 来源：`patches/submodules/lib_webrtc/0001-add-ohos-webrtc-platform-stub.patch`
  - 建议：后续接 HarmonyOS 屏幕捕获能力；没有平台 API 前保持关闭。

- [ ] 内嵌网页：Bot Web Apps 已改走 ArkWeb（`lib_webview/webview/platform/ohos`），但 QtWebEngine/QtWebView 仍未纳入 Qt 构建，非 Bot 的内嵌网页没有后端。
  - 来源：`Telegram/lib_webview/webview/platform/ohos/webview_ohos.cpp`、`scripts/harmony/build-qt-harmony.sh`
  - 建议：需要时把普通内嵌网页也接到同一条 ArkWeb 路线上。

- [x] 原生通知（在线）：已接 Notification Kit，支持显式权限申请/状态刷新、发布与精确/范围清理、点击唤醒、会话分组、隐私头像、自定义声音降级、最多两个通知动作和绝对角标同步。
  - 来源：`Telegram/SourceFiles/platform/ohos/notifications_manager_ohos.cpp`、`harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`
  - 说明：API 22 静音通知使用低提醒等级；通知音量由系统控制。头像、分组、内联回复、动作按钮和角标仍需按设备形态完成真机兼容性矩阵。

- [ ] 离线通知：应用进程未运行时尚无 Push Kit/服务端推送接入，当前原生通知只覆盖 Telegram Desktop 在线进程收到消息后的发布。
  - 建议：单独设计 Push Kit token 注册、Telegram 服务端投递、通知身份映射、点击路由和多账号注销清理，不能复用在线 N-API 命令队列冒充离线能力。

- [x] 通话权限：麦克风和摄像头已接 Qt OHOS `QPermission` 查询与申请；
  显式设置跳转由 entry 调用 API 22 `openPermissionOnSetting()`。通知权限继续由
  原生通知后端管理，文件访问使用 Picker URI 授权，定位权限随定位后端单独实现。
  - 来源：`Telegram/SourceFiles/platform/ohos/specific_ohos.cpp`、
    `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets`
  - 说明：麦克风和摄像头的允许、拒绝、二次申请、外部撤销仍需真机验证。

## P1: 平台集成

- [x] URL scheme / deep link：`tg://`、`telegram://`、`tonsite://` 已在 HAP skills 声明，
  `onCreate`/`onNewWant` 读取 `want.uri` 后经平台事件交给 `QFileOpenEvent`，
  冷启动和热启动均已真机验证。
  - 来源：`harmonyos/entry/src/main/module.json5`、
    `Telegram/SourceFiles/platform/ohos/url_scheme_ohos.cpp`、
    `docs/harmonyos-deep-links.md`
  - 说明：`CheckUrlScheme()` 现在按清单返回 `true`，注册/反注册仍为空实现（清单静态声明）。

- [ ] 系统设置跳转：麦克风和摄像头权限设置已实现；通用
  `OpenSystemSettings()` 仍返回 `false`，音频设备等设置页尚未接入。
  - 来源：`Telegram/SourceFiles/platform/ohos/specific_ohos.cpp`
  - 建议：按剩余设置项映射到 HarmonyOS 设置页面或应用详情页。

- [ ] 自动启动：当前 `AutostartSupported()` 返回 `false`，`AutostartToggle()` 固定失败，`AutostartSkip()` 返回 `true`。
  - 来源：`Telegram/SourceFiles/platform/ohos/specific_ohos.cpp`
  - 建议：确认 HarmonyOS PC 是否允许第三方应用注册开机/登录启动；若不允许，应明确保持禁用。

- [x] 托盘/后台入口：已接入 HarmonyOS PC 状态栏（`@kit.DeskTopExtensionKit` 的 `statusBarManager`）。
  图标、悬停提示、左键恢复窗口、右键菜单（含多账号头像）都已实现，见
  `docs/harmonyos-tray.md`。
  - 来源：`Telegram/SourceFiles/platform/ohos/tray_ohos.cpp`、
    `harmonyos/entry/src/main/ets/qability/QStatusBarTray.ets`
  - 说明：进程常驻保活（长时任务）尚未接入，窗口隐藏后系统仍可能冻结应用。

- [x] 系统媒体控制：已接 `@kit.AVSessionKit`。元数据（标题、艺术家、时长）、播放状态、
  seek 与播放控制命令双向打通；音量仍不支持（系统接管）。
  - 来源：`patches/submodules/lib_base/0001-add-ohos-base-platform-stubs.patch`、
    `harmonyos/entry/src/main/ets/qability/QMediaSession.ets`
  - 说明：封面图尚未传给卡片（C++ 已编码 artwork，ArkTS 侧还没解码成 `PixelMap`）；
    状态栏卡片与媒体键仍需真机验证。

- [ ] 全局快捷键：当前 `GlobalShortcuts::Available()` 和 `Allowed()` 返回 `false`，监听 start/stop 为空。
  - 来源：`patches/submodules/lib_base/0001-add-ohos-base-platform-stubs.patch`
  - 建议：确认 HarmonyOS PC 是否开放全局快捷键 API；没有 API 时保持应用内快捷键即可。

- [ ] 桌面文件管理集成：分四块，前两块已完成。
  - [x] 在文件夹中显示：`base::Platform::ShowInFolder` 用 `QDesktopServices::openUrl`
    打开所在目录。缺点是只能打开目录，不能像 Windows 的 `/select,` 那样选中文件。
  - [x] 下载后处理：`PostprocessDownloaded` 已接暂存目录 + 系统保存对话框
    （见 `file_save_ohos.cpp`），没有下载目录权限时也能落到用户选定位置。
  - [x] 打开方式选择器：`UnsafeShowOpenWithDropdown()` / `UnsafeShowOpenWith()`
    改为下发 `file.openWith` 命令，ArkTS 侧用 `startAbility({
    action: 'ohos.want.action.viewData', uri, type: <UTD>, flags:
    FLAG_AUTH_READ_URI_PERMISSION | FLAG_AUTH_WRITE_URI_PERMISSION })` 拉起；系统在
    有多个候选应用时会自己弹出应用选择框。MIME 经
    `uniformTypeDescriptor.getUniformDataTypeByMIMEType()` 转成 UTD 类型，转不出来
    时退回 `general.file`。
  - [x] 从文件管理器把文件交给 Telegram：`QAbility` 现在解析
    `ohos.want.action.sendData` / `viewData` 里的 `want.uri` 和
    `ability.params.stream`，把文件复制进应用缓存后发 `files.share` 事件；C++ 侧
    （`file_share_ohos.cpp`）先弹出 Telegram 自带的会话选择框（`ShareBox`）：
    - 只选一个会话 ⇒ 切到该会话并弹出发送文件框（可预览、可写说明）；
    - 选了多个会话 ⇒ 直接以文件形式发到每个会话，不经过确认框（对齐 macOS 分享扩展
      的“选完即发”）。
    多会话直发用 `Storage::PrepareMediaList` + `ApiWrap::sendFiles`
    （`SendMediaType::File`）逐个会话发送。`module.json5` 的 `sendData` 入口补了
    `general.image` / `general.video` / `general.audio` / `general.file`。
  - 来源：`Telegram/SourceFiles/platform/ohos/file_utilities_ohos.h`、
    `Telegram/SourceFiles/platform/ohos/file_share_ohos.cpp`、
    `harmonyos/entry/src/main/module.json5`、`QAbility.ets`、`PlatformBridge.ets`

- [x] 拖放与剪贴板：协议和限制见 `docs/harmonyos-drag-drop-clipboard.md`。
  - [x] 拖入可接受性：拖拽 enter/move 阶段系统不给 UDMF 内容，Qt 侧占位
    `QMimeData` 改为携带真实占位文件 URL，应用侧不再一律判为不可接受。
  - [x] 剪贴板写出：改为一次性写入 `OH_Pasteboard`，不再依赖本进程的懒加载回调。
  - [x] 拖出文件到文件管理器：文件 URI 记录补上 `fileType` 和
    `OH_UdsFileUri_SetAuthPolicy(UDMF_PERM_READ)`，并丢掉会把类型列表污染成
    `flex.*` 的内部 MIME 记录，文件管理器不再判“types not match”。
  - [x] 另存为：拆成 `file.pick`（点击即弹系统保存框）+ `file.copy`
    （文件写完再拷到用户选定位置），不再等文件落盘后才弹框。
  - [ ] 拖出图片：图片拖拽目前只带位图数据，落到文件管理器不会变成文件；
    需要时按同样方式补一条临时文件记录。
  - 来源：`patches/qtbase/0006-ohos-drag-drop-and-clipboard.patch`、
    `Telegram/SourceFiles/platform/ohos/file_save_ohos.cpp`、
    `Telegram/SourceFiles/window/main_window.cpp`

## P2: 增强能力

- [ ] 当前位置/地址解析：当前精确定位和地址解析都回调空对象。
  - 来源：`Telegram/SourceFiles/platform/ohos/current_geo_location_ohos.cpp`
  - 建议：接定位 Kit；地址解析可先使用网络反查或平台地理编码。

- [ ] 图片文字识别：当前 `IsAvailable()` 返回 `false`，`RecognizeText()` 返回空结果。
  - 来源：`Telegram/SourceFiles/platform/ohos/text_recognition_ohos.h`
  - 建议：接 OCR/AI 能力后恢复媒体查看器文字识别。

- [ ] 系统翻译：当前 `IsTranslateProviderAvailable()` 返回 `false`，`CreateTranslateProvider()` 返回 `nullptr`。
  - 来源：`Telegram/SourceFiles/platform/ohos/translate_provider_ohos.h`
  - 建议：有平台翻译 API 后接入；否则继续使用 Telegram 服务端/客户端已有翻译路径。

- [ ] 电源管理：当前阻止休眠 `BlockPowerSave()` / `UnblockPowerSave()` 为空，最后输入时间返回 `std::nullopt`。
  - 来源：`patches/submodules/lib_base/0001-add-ohos-base-platform-stubs.patch`
  - 建议：视频播放、通话、下载场景需要确认是否应阻止休眠。

- [ ] 触觉反馈：当前 `Haptic()` 为空实现。
  - 来源：`patches/submodules/lib_base/0001-add-ohos-base-platform-stubs.patch`
  - 建议：PC 端可低优先级；触屏/平板形态再考虑。

- [ ] 无障碍屏幕阅读器状态：OHOS 排除了 Linux screen reader 实现，回落到通用状态。
  - 来源：`patches/submodules/lib_base/0001-add-ohos-base-platform-stubs.patch`
  - 建议：接系统无障碍状态变更，用于优化动画、朗读等行为。

- [ ] 窗口管理细节：特殊窗口 helper 为 `nullptr`，全屏事件流为 `rpl::never()`，窗口 margins 不支持，部分 transient/overlap/native menu 接口为空。
  - 来源：`patches/submodules/lib_ui/0001-add-ohos-ui-platform-stubs.patch`
  - 建议：现在基础窗口已可用；后续重点验证弹窗置顶、全屏切换、置顶浮窗、菜单位置和多屏。

- [ ] 默认应用图标：`DefaultApplicationIcon()` 返回空图像。
  - 来源：`Telegram/SourceFiles/platform/ohos/specific_ohos.cpp`
  - 建议：从 HAP 资源或 Qt resource 读取统一图标。

## 构建期开关需要重新评估

- [ ] 自动更新：`DESKTOP_APP_DISABLE_AUTOUPDATE=ON`，`Launcher::launchUpdater()` 返回 `false`。
  - 来源：`scripts/harmony/build-tdesktop-harmony.sh`、`Telegram/SourceFiles/platform/ohos/launcher_ohos.cpp`
  - 建议：HAP/签名模型下大概率应保持禁用，走应用商店或外部分发更新。

- [ ] 崩溃上报：`DESKTOP_APP_DISABLE_CRASH_REPORTS=ON`。
  - 来源：`scripts/harmony/build-tdesktop-harmony.sh`
  - 建议：短期用 `/data/log/faultlog/faultlogger`；后续决定是否接 Telegram crash report 或 HarmonyOS 日志导出。

- [ ] Linux/X11/DBus/Wayland 桌面集成：`DESKTOP_APP_DISABLE_LINUX_DESKTOP_INTEGRATION=ON`、`DESKTOP_APP_DISABLE_X11_INTEGRATION=ON`，Qt 也关闭 `FEATURE_dbus`、Wayland 相关模块。
  - 来源：`scripts/harmony/build-tdesktop-harmony.sh`、`scripts/harmony/build-qt-harmony.sh`
  - 建议：保持不复用 Linux 桌面集成，逐步用 `platform/ohos` 替代。

- [ ] 系统 spellchecker：`DESKTOP_APP_USE_HUNSPELL_ONLY=ON`，OHOS spellcheck fallback 返回空语言列表。
  - 来源：`scripts/harmony/build-tdesktop-harmony.sh`、`patches/submodules/lib_spellcheck/0001-add-ohos-spellcheck-fallback.patch`
  - 建议：先依赖 Hunspell；有 HarmonyOS 系统拼写 API 后再接。

- [ ] Qt PrintSupport：`FEATURE_printsupport=OFF`。
  - 来源：`scripts/harmony/build-qt-harmony.sh`
  - 建议：Telegram 主流程影响低；需要打印能力时再恢复。

- [ ] Qt Vulkan / ShaderTools / QSB：Qt target 关闭 `FEATURE_vulkan`、`BUILD_qtshadertools`，Telegram 侧 OHOS 下找不到 `qsb` 时跳过 shader 生成。
  - 来源：`scripts/harmony/build-qt-harmony.sh`、`Telegram/cmake/qrhi_shaders.cmake`
  - 建议：如果后续媒体/动画渲染出现 QRhi shader 问题，需要补 host `qsb` 或打开 `qtshadertools`。

- [ ] QtWebEngine / QtWebView / QtMultimedia / QtVirtualKeyboard 等模块：当前 Qt 构建只保留 Telegram 必需模块，多个 Qt addon 关闭以降低编译复杂度。
  - 来源：`scripts/harmony/build-qt-harmony.sh`
  - 建议：按实际功能需求逐个打开，不一次性恢复全部模块。

## 已知保留策略

- [ ] 不恢复 Linux 专属实现：被 `DESKTOP_APP_OHOS` 移除的 Linux platform source 不应直接硬接回主构建，应在 `platform/ohos` 或 submodule patch 中提供 OHOS 实现。
- [ ] 不让运行库来自 brew：运行库继续由源码构建输出到 `.build/build-runtime-ohos/install`，SDK 例外只允许 `libc++_shared.so`、OHOS SDK/sysroot 这类平台来源。
- [ ] 不在构建产物后处理后忘记签名：只有最终运行 ELF 和 `.so` 需要签名；`.a`、`.o`、编译器/链接中间产物不需要。
