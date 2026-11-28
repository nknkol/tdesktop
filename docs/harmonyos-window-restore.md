# HarmonyOS 窗口恢复与闪烁

## 现象

关闭窗口（收起到底栏状态栏）后隔一段时间再打开，窗口会先显示上一次的画面，
然后整窗变白，再重新画出内容。

录屏逐帧分析（6.8 秒、约 58fps）：

- 整窗空白持续 **0.2~0.7 秒**；
- 白的时候左侧文件夹栏、会话头像全部消失，只剩空的 UI 骨架；
- 之后内容整体回来。

不是「闪一下」，而是**窗口被用空白的 backing store 重画了一遍**。

60Hz 下只看到一帧白、120Hz 下能看到多帧：说明空白持续的实际时间是固定的，
刷新率越高、被采样到越多。

## 关闭与恢复的路径

| 步骤 | 位置 | 结果 |
|---|---|---|
| 点关闭 | `MainWindow::hideNoQuit` → `minimizeToTray` → `closeWithoutDestroy` | Qt 隐藏窗口 |
| 通知系统 | `Platform::MainWindow::closeWithoutDestroy` → `HideToStatusBar()` | ArkTS `context.hideAbility()`，窗口从任务栏消失 |
| 重新打开 | `context.showAbility()` → `QAbility.onNewWant` / `onForeground` | 能力回到前台 |
| Qt 侧 | `handleAbilityOnForeground` → `updateApplicationState(ApplicationActive)` | 之前**不重绘任何窗口** |
| 首帧 | ArkUI 布局完成、XComponent attach | `surface expose` → 第一次 `paint` |

`hideAbility()` 会销毁窗口的 surface，恢复时 surface 需要重新创建，
这段时间 ArkUI 只能画出窗口底色（`#ffffff`），就是那一片白。

## 四个独立的问题与修法

### 1. 恢复时窗口完全不重绘

`handleAbilityOnForeground` 只调用 `updateApplicationState`，之后没有任何窗口收到
expose。实测 02:51 那次恢复，Qt 侧连一个 `paint` 都没有。

修法 `patches/qtbase/0008-ohos-re-expose-windows-on-foreground.patch`：
在 `updateApplicationState` 的 `ApplicationActive` 分支末尾对所有可见顶层窗口
重发一次 expose。

### 2. 重复的整窗 expose

`qohosplatformwindow.cpp` 里两处无条件下发整窗 expose：

- `setExposedFromOhos()`：曝光状态没变也发；
- `setWindowGeometryFromOhos()`：几何尺寸和位置都没变也发。

启动/恢复时系统会重复上报几何，于是每次上报都触发一次整窗重绘。
实测把冷启动的整窗 expose 从 3 次降到 1 次。

修法 `patches/qtbase/0007-ohos-avoid-duplicate-exposes-on-restore.patch`。

### 3. 窗口底色与主题不一致

窗口底色由 `resources/*/element/color.json` 的 `start_window_background` 决定，
默认是 `#FFFFFF`。虽然浅色主题下恰好一致，但它不会跟着 Telegram 的调色板走。

修法：`MainWindow::updatePalette()` 把 `st::windowBg` 的颜色通过平台命令
`window.background` 发给 ArkTS，最终调用 `window.setWindowBackgroundColor()`。

注意两个时机问题：

- `onWindowStageCreate` 里调用会报 `This window state is abnormal.`（窗口还没就绪）；
- `onForeground` 里调用也可能报同样的错，所以失败可以接受，下次调色板变化会重发。

### 4. 空白的 surface 窗口（主要症状）

即使上面三条都修好，`showAbility()` 到第一次 `paint` 之间仍有约 100~330ms 是空白，
这是 surface 重建的固有开销。

修法：**用关闭时的最后一帧盖住这段时间**。

1. `Platform::MainWindow::closeWithoutDestroy()` 里 `QWidget::grab()` 截图，
   存成 JPEG（质量 85）；
2. 通过平台命令 `window.snapshot { shown: true }` 通知 ArkTS；
3. ArkTS 写进 `AppStorage`，`MainWindowNativeNode.ets` 里用 `@StorageLink` 绑定，
   在 XComponent 之上叠一层 `Image`；
4. 恢复后等画面稳定再撤图，见下一节。

### 快照文件放在哪里

必须写进 **ArkUI 的 `context.cacheDir`**：

```
/data/app/el2/100/base/<bundle>/haps/entry/cache/window-snapshot.jpg
```

而 `psAppCachePath()` 返回的是 `/data/app/el2/100/base/<bundle>/cache/`——
**两者不是同一个目录**，写错位置时 `Image` 会静默加载失败，表现为「快照没生效」。

可以在 `MainWindowNativeNode.aboutToAppear` 里用 `fileIo.accessSync` 打日志确认。

### 撤图时机

第一版在「第一次整窗重绘」时就撤图，结果撤掉的瞬间露出的正是那张白色骨架，
等于没修。

现在改成**画面安静下来才撤**：

- 必须已经出现过一次覆盖 ≥25% 窗口面积的重绘；
- 之后连续 250ms 没有新的重绘才撤；
- 上限 2.5 秒强制撤。

实测恢复后的重绘分布在 `+98ms / +147ms / +1053ms / +1309ms`，
所以旧画面会一直盖到约 1.5 秒，直到内容真正稳定。

## 残余

撤图后、新内容呈现前仍可能有一帧过渡，属于 `Image` 叠加层本身的一帧开销，
用户侧观感为「几乎察觉不到的一瞬间」。要彻底消除需要系统级的窗口快照能力。

## 诊断

- `cache/window-restore.log`：每次 `show` 开始记录，含 `show`/`surface expose`/
  `surface updateRequest`/`paint`/`resize`/`activation`，每次 show 上限 2000 条、
  只记录 show 之后 4 秒内的 `paint`。文件每次启动清空。
- `files/telegram_window_debug.log`：含 `QAbility::onForeground` /
  `QStatusBarTray: hideAbility` / `PlatformBridge snapshot` 等生命周期与命令日志。
