# HarmonyOS 拖放与剪贴板

## 范围

覆盖三个走同一套 UDMF（统一数据管理框架）的能力：

1. 从文件管理器/桌面把文件拖进 Telegram；
2. 把聊天里的图片、文件拖出到文件管理器、桌面；
3. 剪贴板：从外部粘贴进 Telegram（已可用），以及从 Telegram 复制出去。

Qt 侧的实现都在平台插件里，改动通过 `patches/qtbase/0006-ohos-drag-drop-and-clipboard.patch`
进入源码树。

## 分层

| 层 | 位置 | 职责 |
|---|---|---|
| 系统 | ArkUI 拖拽事件 / `OH_Pasteboard` | 拖拽的 enter/move/leave/drop 与剪贴板读写，数据统一用 UDMF |
| Qt 平台插件 | `src/plugins/platforms/ohos/render/qohosnativedrageventshandler.cpp` | 把 ArkUI 拖拽事件翻成 `QWindowSystemInterface::handleDrag/handleDrop` |
| Qt 平台插件 | `src/plugins/platforms/ohos/qohosudmfconversions.cpp` | `QMimeData` ⇄ UDMF 双向转换，拖拽起拖与落点共用 |
| Qt 平台插件 | `src/plugins/platforms/ohos/qohosclipboardobject.cpp` | 剪贴板读写（`OH_Pasteboard`） |
| Qt 平台插件 | `src/plugins/platforms/ohos/qohosplatformdrag.cpp` | `QDrag::exec()` → `OH_ArkUI_StartDrag` |
| Telegram | `storage/storage_media_prepare.cpp`、`dialogs/dialogs_widget.cpp`、`history/history_drag_area.cpp` | `ComputeMimeDataState()` 决定是否接受拖入 |
| Telegram | `window/main_window.cpp` `launchDrag()` | 起拖入口，`QDrag` + `text/uri-list`/`image` |

## 拖入（文件 → Telegram）

1. ArkUI 在 `NODE_ON_DRAG_ENTER` / `NODE_ON_DRAG_MOVE` 触发时，**拿不到 UDMF 内容**，
   只能拿到数据类型名（如 `general.file-uri`）。这是系统限制，数据只在 `NODE_ON_DROP` 可取。
2. 之前 Qt 用“空 URL 列表”造占位 `QMimeData`，Telegram 的
   `ComputeMimeDataState()` 读到零个 URL 直接返回 `None`，于是整片区域都回
   `Qt::IgnoreAction`，系统画禁止图标，落点也不会发生。
3. 现在占位数据带一个真实存在的本地占位文件 URL
   （`<tmp>/qt-ohos-drag-placeholder.png`，首次使用时生成 1×1 PNG），
   `ComputeMimeDataState()` 判为可接受，落点才轮到真实 UDMF 数据。
4. `NODE_ON_DROP` 时把 UDMF 转成 `QMimeData`（`general.file-uri` → `text/uri-list`），
   交给 Qt 主线程处理；等待上限从 50 ms 放宽到 500 ms，避免慢一轮就判失败。

## 拖出（Telegram → 文件管理器）

1. `MainWindow::launchDrag()` 造 `QDrag`，内容通常是 `text/uri-list`（文件）或
   `application/x-qt-image` + `image/jpeg`（图片）。
2. `QOhosPlatformDrag::drag()` 调 `OH_ArkUI_StartDrag`，系统接手后弹跟手图。
3. 起拖失败现在会立刻返回 `Qt::IgnoreAction`，不再无响应地卡在事件循环里。
4. 路径 → `file://` URI 用 `OH_FileUri_GetUriFromPath`；转换失败时退化为原始路径，
   不再写入空 URI（空 URI 会让整个拖拽数据非法，落点方一律拒绝）。
5. **`general.file-uri` 记录必须带文件类型**：官方做法是构造
   `uniformDataStruct.FileUri`（`oriUri` + `fileType`），落点方据此判断能否处理，
   并通过 UDMF 的 `startDataLoading()` 把文件**拉取**到自己的沙箱——不需要目标应用
   能直接读我们的沙箱路径。Qt 之前只设了 URI 没设 `fileType`，落点方会“接受落下但
   什么也拷不到”，表现就是拖出去没反应。现在按扩展名映射成
   `general.image` / `general.video` / `general.audio` / `general.file` 一并写入。

6. **文件 URI 必须带授权策略**：这是最终让拖出能用的那一条。ArkTS 侧
   `unifiedDataChannel.File` 记录有 `uriAuthorizationPolicies` 字段，官方文档写明
   拖拽场景对文件 URI 的**默认授权是 READ+WRITE+PERSIST**（接住拖拽的应用能改原文件、
   且一直保有访问权）。ArkTS 写法显式设成 `[UriPermission.READ]`；C 侧对应
   `OH_UdsFileUri_SetAuthPolicy(uds, UDMF_PERM_READ)`（API 26.0.0 起）。
   Qt 之前完全没设这个字段，落点方拿到 URI 却没有读权限：它能显示文件名、能回“落入成功”，
   但读不到内容——文件管理器里不进文件、浏览器里是一个坏图。现在用 `dlsym` 拿符号并设
   `UDMF_PERM_READ`（取不到符号时只记一条警告，不影响普通拖拽）。

7. **拖拽数据里不能有内部标记记录**：这是最终打通拖出的原因。Telegram 的
   `application/x-td-forward`、Qt 的 `io.qt.ohos.appInfoData` 这类内部 MIME
   会被 UDMF 映射成 `flex.xxxx` 形式的临时类型号，它们会出现在**记录的类型列表**里。
   文件管理器按类型列表匹配，一看到不认识的 `flex.*` 就整条记录判为
   “drag data types not match” 并跳过——所以它既能显示文件名、又回“落入成功”，
   却什么都不拷。现在转换时丢弃所有映射成 `flex.*` 的条目，空记录也不再塞进 UDMF
   数据；拖出去的只剩一条干净的 `general.file-uri`（带 `general.file` 类型 +
   只读授权）。

排查时用 `hilog` 直接看落点方的日志最有效，例如文件管理器会打印：

```
FileMgr: UdmfUtil:getRecordData, drag data types not match: general.file,flex.zh45...
```

参考：

- 华为官方最佳实践《统一拖拽》的“本地文件拖拽保存”一节
  （`bpta-unified-drag-and-drop`）：`FileUri` + `startDataLoading({destUri})` 流程；
- 官方 API 文档 `js-apis-data-unifieddatachannel`：`uriAuthorizationPolicies`
  默认值 READ+WRITE+PERSIST、只对单次数据生效；
- 同机 `Workspace/Otter` 项目的 `AssetGridPane.fileRecordFor()`：拖出时给每条素材
  建 `unifiedDataChannel.File`/`Image` 记录并显式设 `uriAuthorizationPolicies`。

## 剪贴板

- 读：`QOhosClipboardObject::getPasteboardDataWithLazyFetch()`，需要
  `ohos.permission.READ_PASTEBOARD`。从文件管理器复制文件再粘贴进输入框走的就是这条路。
- 写：`setMimeDataSync()` 现在**一次性把数据写进剪贴板**（`makeUdmfDataFactoryFromQMimeData`），
  不再挂“按需提供”的回调。原来图片走 provider 懒加载，别的应用粘贴时如果 Telegram
  已被系统挂起，回调答不上来，粘贴就是空的。
- 写入的 UDMF 记录：文本 → `general.plain-text`；图片 → `general.pixelmap` +
  `general.jpeg` 字节；文件列表 → `general.file-uri`。

## 排查方法

- `/data/app/el2/100/base/org.telegram.desktop/cache/drag-diag.log`：起拖的 MIME 类型和
  `QDrag::exec()` 的结果动作。
- `/data/app/el2/100/base/org.telegram.desktop/cache/download-diag.log`：另存为的暂存路径、
  `file.pick` / `file.copy` 下发与结果、下载目录解析。
- `/data/app/el2/100/base/org.telegram.desktop/files/telegram_window_debug.log`：
  ArkTS 侧 `PlatformBridge pick/copy ...` 日志（选择器返回、拷贝结果）。

## 另存为（保存到指定位置）

早先的实现是“先写暂存文件，写完再弹系统保存框”：用户点“另存为”后要等文件写进暂存
目录（轮询做大小稳定判定）才看到选择器，体感有明显延迟。现在拆成两步：

| 命令 | 时机 | 说明 |
|---|---|---|
| `file.pick` | 用户点“另存为”的瞬间 | 立刻弹系统保存框，返回用户选定的 URI |
| `file.copy` | 暂存文件写完后 | 把暂存文件拷到刚才的 URI |

对应 C++ 侧状态：`Pending`（等文件写完）→ `Ready`（文件写完，等 URI）→ 拷贝完成。
任一环节失败或 90 秒没等到 URI 就清理该条目，文件留在缓存目录里不占用用户空间。

## 踩过的坑

- 拖入阶段系统不给数据，只能先用占位 `QMimeData` 过掉应用侧的可接受性判断。
- 占位 URL 必须是**真实存在**的图片文件：文件不存在时 `QImageReader::canRead()` 为假，
  `ComputeMimeDataState()` 会判成普通文件类型，行为不一致。
- `OH_ArkUI_StartDrag` 失败时必须跳出 `QDrag::exec()` 的事件循环，否则窗口直接卡死。
- 剪贴板写数据不要依赖 provider 懒加载：接收方读剪贴板时本进程可能已经被冻结。
- `OH_FileUri_GetUriFromPath` 转不出 URI 时不要写空串，整个 UDMF 记录会作废。
