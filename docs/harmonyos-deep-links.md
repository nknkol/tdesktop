# HarmonyOS Deep Link（tg:// 等自定义 URI）

## 范围

其他应用（浏览器、邮件、聊天软件）点击 `tg://`、`telegram://`、`tonsite://`
链接时拉起 Telegram，并把 URI 送到对应会话 / 功能页。冷启动（进程不存在）
和热启动（已有进程）走同一套路径。

## 分层

| 层 | 位置 | 职责 |
|---|---|---|
| HAP 清单 | `harmonyos/entry/src/main/module.json5` | 声明 skills 的 actions / entities / uris，让系统把 URI 匹配到 `QAbility` |
| ArkTS | `harmonyos/entry/src/main/ets/qability/QAbility.ets` | `onCreate` / `onNewWant` 读取 `want.uri`，校验 scheme 后回传事件 |
| entry C++ | `harmonyos/entry/src/main/cpp/hello.cpp` | `sendPlatformEvent` 的 N-API 入口；Qt 侧未注册回调时排队 |
| 平台桥 | `Telegram/SourceFiles/platform/ohos/specific_ohos.cpp` | 事件分发给第一个返回 `true` 的处理器；注册后补发排队事件 |
| Telegram C++ | `Telegram/SourceFiles/platform/ohos/url_scheme_ohos.cpp` | 归一化 URI，投递 `QFileOpenEvent` |
| 应用 | `core/application.cpp` | `QEvent::FileOpen` → `cRefStartUrls` → `checkStartUrls` → `openLocalUrl` |

复用 macOS 的 `QFileOpenEvent` 通道，因此激活窗口、启动期挂起 URL、
登录后才消费 URL 等行为与桌面版一致，不需要在 OHOS 单独实现一套路由。

## 清单配置

```json5
{
  "entities": ["entity.system.browsable"],
  "actions": ["ohos.want.action.viewData"],
  "uris": [
    { "scheme": "tg" },
    { "scheme": "telegram" },
    { "scheme": "tonsite" }
  ]
}
```

只配置 `scheme` 时系统按「最左 uri 匹配」处理：调用方的 uri 以 `tg://`
开头即匹配，`tg://resolve?domain=x`、`tg://join?invite=...` 都能进来。
配置里不能写 `tg:resolve?domain=x` 这种省略 `//` 的形式，前缀表达式固定为
`scheme://`，所以 ArkTS 侧会把 `tg:` 归一化成 `tg://`。

`entity.system.browsable` 只是声明能力：调用方带了该 entity 时匹配成功，
调用方不带 entity 时同样匹配成功。

## 事件协议

ArkTS → C++：

```json
{ "version": 1, "type": "urlscheme.open", "url": "tg://resolve?domain=telegram" }
```

- `url` 原样来自 `want.uri`，长度上限 8192。
- ArkTS 只放行 `tg` / `telegram` / `tonsite` 三种 scheme，其他 Want
  （文件分享等）不会产生事件。
- C++ 侧再校验一次：去掉多余 `/`，`tg`/`telegram` 统一为 `tg://`，
  `tonsite` 统一为 `tonsite://`，然后投递 `QFileOpenEvent`。

## 排队与补发

冷启动时 `QAbility.onCreate` 早于 Qt 的 `main()`，事件到达时 C++ 侧还没有
任何处理器。两级排队保证不丢：

1. `hello.cpp` 的 `PendingPlatformEvents`（上限 16）缓存没有回调时的事件。
   回调现在返回 `bool`，未被任何处理器接管的事件会留在队列里，而不是被丢弃。
2. `specific_ohos.cpp` 的 `AddPlatformEventHandler` 先挂处理器再注册回调，
   注册后调用 `TelegramFlushPlatformEvents` 重放队列。

因此处理器注册顺序不重要：WebView 传输先注册、Deep Link 处理器后注册，
`urlscheme.open` 也会在后者挂上之后才被消费。

## 验证

清单匹配（系统侧）：

```bash
hdc shell bm dump -n org.telegram.desktop | grep -A 20 '"skills"'
```

显式 Want 带 URI（验证端到端，需要应用可被拉起）：

```bash
hdc shell aa start -b org.telegram.desktop -a QAbility -U "tg://resolve?domain=telegram"
```

`hdc shell` 不支持按 scheme 做隐式跳转模拟，所以 `aa start -U` 验证的是
「want.uri → ArkTS → 事件 → 会话」这一段；skills 匹配只能由真实点击或
`bm dump` 配置检查覆盖。

热启动验证：先让应用停在后台，再执行同一条 `aa start`，应走 `onNewWant`。

失败排查：`hdc shell hilog | grep -i 'Deep Link'`（或看应用日志里的
`Deep Link: opening ...` / `Deep Link Error: ...`）。
