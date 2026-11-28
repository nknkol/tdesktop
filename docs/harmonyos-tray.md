# HarmonyOS 系统托盘（状态栏图标）

## 范围

HarmonyOS PC 把“托盘”放在状态栏（右下角）。本实现只做两件事：

1. 主窗口关闭后收进状态栏，点图标把窗口叫回来；
2. 登录多个账号时，右键菜单列出各账号（头像 + 名字），点一下切过去。

其余桌面版托盘功能（通知开关、单独退出项、消息气泡）没有移植：系统会在
右键菜单末尾自动追加“退出”，通知开关不在本次范围内。

## 分层

| 层 | 位置 | 职责 |
|---|---|---|
| 平台 API | `@kit.DeskTopExtensionKit` 的 `statusBarManager` | 系统状态栏图标、悬停提示、左键事件、右键菜单 |
| ArkTS | `harmonyos/entry/src/main/ets/qability/QStatusBarTray.ets` | 注册图标、解码白/黑图标与菜单头像、转发点击事件 |
| 命令路由 | `harmonyos/entry/src/main/ets/qability/PlatformBridge.ets` | 解析 `tray.*` 命令（不含 `operationId`） |
| 平台桥 | `Telegram/SourceFiles/platform/ohos/specific_ohos.cpp` | 命令下发、事件分发给处理器 |
| Telegram C++ | `Telegram/SourceFiles/platform/ohos/tray_ohos.cpp` | `Platform::Tray` 实现：菜单项、头像 PNG 编码、点击回调 |
| 应用层 | `Telegram/SourceFiles/tray.cpp` | 菜单文案、账号列表（`tray_accounts_menu.cpp`，原本只在 macOS 编译） |

## 协议

命令（C++ → ArkTS，无 `operationId`）：

| 命令 | 字段 | 说明 |
|---|---|---|
| `tray.create` | `title` | 注册状态栏图标；`quickOperation.abilityName` 传空串，左键只发事件不弹面板 |
| `tray.menu` | `items[]`（`id`、`title`、可选 `iconPng`） | 重建右键菜单，最多 20 项 |
| `tray.hover` | `hover` | 悬停提示（应用名） |
| `tray.destroy` | — | 摘掉图标 |
| `window.hide` | — | `context.hideAbility()`，把整个 UIAbility 收进状态栏 |
| `window.show` | — | `context.showAbility()`，把 UIAbility 拉回前台 |

事件（ArkTS → C++）：`tray.created`、`tray.unavailable`、`tray.click`、
`tray.menu`（带 `id`，即菜单项的 `menuCode`）。

## 关键约束

- `addToStatusBar` 的参数校验很严：**空的 `statusBarGroupMenu` 数组会报 401**。
  首次注册时菜单还没建好，所以菜单为空时干脆不传该字段。
- 菜单项不能执行代码，只能 `notifyOnly: true` 回传 `menuCode` 或启动应用内
  UIAbility；点击经 `rightMenuClick` 事件回到 ArkTS。
- 状态栏图标必须是白/黑两套 24vp：`tray_white.png`、`tray_black.png`，
  由 `scripts/harmony/make-app-icons.py` 从官方图标生成。
- 菜单头像走 `options.icon`（API 24 起），C++ 把 `Ui::DynamicImage` 编成
  48px PNG + base64 下发，ArkTS 解码成 PixelMap；头像更新时会重发菜单。
- 一个应用只能挂一个状态栏图标，且图标随进程销毁而消失。所以图标存在就
  说明进程还活着，左键**不需要也不允许**再启动应用（见下）。
- 窗口的隐藏/显示必须走 UIAbility：`context.hideAbility()` /
  `context.showAbility()`。Qt OHOS QPA 的 `QOhosPlatformWindow::setVisible`
  只翻转内部标志，主窗口的 `QWidget::hide()` 在屏幕上看不出变化，
  所以 `closeWithoutDestroy()` 里额外下发 `window.hide`。

## 与桌面版的差异

- 桌面版点托盘图标是“显示/隐藏”切换（`isActiveForTrayMenu`）；这里同样复用
  `Core::Tray` 的逻辑，ArkTS 只把左键转成 `tray.click`，由 Qt 决定收起来
  还是叫回来，再通过 `window.hide` / `window.show` 落到 UIAbility 上。
- 桌面版的“退出 Telegram”“通知开关”两项在 HarmonyOS 上不显示（退出交给系统
  菜单项）。
- 未读数不画进图标：24vp 的状态栏图标放数字看不清，图标只区分应用身份。

## 踩过的坑

- **左键不能调 `startAbility`**。`QAbility` 的 `launchType` 是 `specified`
  （Qt 要多实例），只要调 `startAbility`，哪怕带
  `processMode: ATTACH_TO_STATUS_BAR_ITEM`，系统都会新建一个 QAbility
  实例；同一进程里再初始化一遍 QPA 会直接闪退。日志特征：`QAbility::onCreate()`
  + `onWindowStageCreate()` 成对反复出现。
- `addToStatusBar` 的空 `statusBarGroupMenu` 会报 `401 invalid parameter`。
- `hideAbility()` / `showAbility()` 要求应用已在状态栏有图标，否则报
  `16000067`；所以只在图标注册成功后才下发 `window.hide`。
- **系统菜单里的“退出”会因为我们的关窗拦截而失效**。托盘退出属于 PC 的
  “批量退出”：系统先回调 `onPrepareToTerminate(Async)`，再逐个关窗口。Qt 的
  默认实现是“关 `QWindow`”，而我们的 `closeEvent` 会忽略事件收进托盘，
  于是系统认为窗口不愿关闭，取消退出。现在的做法是自己接管：`onPrepareToTerminate`
  先给 C++ 发 `app.quit`（走 `Core::Quit()` 正常收尾）并返回 `true` 挡掉系统
  的关闭，退出流程走完后由 `Platform::finish()` 发 `app.terminate` 调
  `context.terminateSelf()`；另有 5 秒兜底，无论如何进程都会结束。

- **关闭按钮的悬停高亮会被“冻”住**。`Ui::AbstractButton` 只在自己被
  `setVisible` 或 `isHidden()` 变化时清状态；父窗口整体隐藏时子控件收不到
  `Leave`，高亮就留在那里，窗口再显示出来还亮着，直到下一次鼠标移动。
  `WindowControls::resetHoverState()` 在 `closeWithoutDestroy()` 和
  `showEvent` 里各清一次。

## 待办

- 进程常驻：窗口隐藏后应用仍可能被系统冻结，需要结合
  `backgroundTaskManager` 的 `TASK_KEEPING` 长时任务（会多一条常驻通知）。
- 未读数：可考虑在悬停提示里带未读条数。
