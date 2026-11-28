# HarmonyOS 内嵌网页（ArkWeb）

## 范围

聊天内 Bot Web Apps（Mini App）与后续内嵌网页共用同一套 ArkWeb 后端，QtWebEngine
和 QtWebView 未纳入 HarmonyOS 构建。当前覆盖创建、导航、前进后退、JS 执行、
JS 桥、系统对话框、文件选择、下载和新窗口请求。

## 分层

| 层 | 位置 | 职责 |
|---|---|---|
| Telegram C++ | `Telegram/lib_webview/webview/platform/ohos/` | `Webview::Interface` 实现、命令编码、事件分发、把内容节点嵌进 Qt 窗口 |
| 平台桥 | `Telegram/SourceFiles/platform/ohos/specific_ohos.cpp` | `SendCommandToPlatform`、平台事件表、`AddPlatformEventHandler` |
| entry C++ | `harmonyos/entry/src/main/cpp/hello.cpp` | N-API 线程安全函数、命令排队、事件 FIFO |
| ArkTS | `harmonyos/entry/src/main/ets/qability/` | `PlatformBridge` 解析命令、`QArkWebHost` 构建 `Web` 组件并回传事件 |

命令用 `TelegramPlatformCommand`（N-API threadsafe function）下发，单条上限
768 KiB；事件用 `entryNativeModule.sendPlatformEvent` 回传，单条上限 16 KiB。
`DispatchPlatformEvent` 只把事件分发给第一个返回 `true` 的处理器，因此 WebView
处理器只接管 `webview.` 前缀的事件。

## 协议

命令（C++ → ArkTS）：

| 命令 | 关键字段 |
|---|---|
| `webview.create` | `id`、`url`、`init`（注入脚本） |
| `webview.navigate` | `id`、`url` |
| `webview.eval` | `id`、`init`（要执行的脚本） |
| `webview.reload` / `back` / `forward` / `history` | `id` |
| `webview.destroy` | `id` |
| `webview.dialogAnswer` | `id`、`requestId`、`accepted`、`isPrompt`、`text` |

事件（ArkTS → C++）：`webview.created`（带 `handle`）、`webview.progress`、
`webview.pageBegin`、`webview.pageEnd`、`webview.title`、`webview.message`、
`webview.dialog`、`webview.download`、`webview.newWindow`、`webview.history`、
`webview.error`。

两点必须保持：

- 可选字段（`url`、`init`、`text`）必须用 `optionalString` 解析。`boundedString`
  在键缺失时返回 `null`，会被当成非法命令整条丢弃——这曾导致所有 `webview.*`
  命令被静默拒绝、面板只剩透明的空子窗口。
- `TelegramPlatformCommand` 在 ArkTS handler 注册前把命令排队（上限 32 条），
  注册后补发；分发用模块级 `dispatchPlatformCommand`，Ability 重建后旧的
  `PlatformBridge` 不会吞掉命令。

## 窗口与渲染

Bot Web App 面板是独立浮窗：`AttachBotWebView` 在首次 `show` 之前给窗口设置
`_q_platform_ohos_floatWindow` 属性，QPA 才会把它创建成 `FloatWindow`，主窗口
最小化时它保持独立。面板强制窗口模式（`_fullscreen = false`）。

ArkWeb 内容由 `ComponentContent` + `wrapBuilder` 构建，`getContentNodeHandle`
拿到 ArkUI 节点句柄，经 QPA 的 `ohos.contentNodeToWindowId` 转成窗口 id，再由
`QWidget::createWindowContainer` 嵌入 Qt 窗口。内容节点未创建时该容器是空的原生
子窗口，表现为面板主体透明。

挂载必须等宿主窗口真正 expose：`webview.created` 回到 C++ 时，面板浮窗经常还在
显示过程中，此时把内容节点挂上去，节点会被挂进一棵尚未显示的 ArkUI 节点树，之后
不再生效，面板就一直透明。`attachForeignWindow()` 因此先看 `QWidget::isVisible()`
和 `QWindow::isExposed()`，未就绪就每 25 ms 重试（最多 500 ms 后兜底挂载）。
日志里曾经完全正常、删掉调试日志后又变成透明，就是这条毫秒级时序在起作用。

## 已知限制

`data:` 协议与 `navigateToData`、Range 请求、按 token 隔离的存储、缩放控制、
全屏、IME 组合输入、右键菜单和 DevTools 尚未实现；`window.open` 目前转成外部
打开，`tel:`/`mailto:`/`tg:` 由现有链接处理链覆盖。
