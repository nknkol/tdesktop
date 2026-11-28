# HarmonyOS 通用权限

## 当前范围

Telegram Desktop 当前通用权限接口只包含麦克风和摄像头。通知权限继续由原生
通知后端管理，文件访问使用系统 Picker 的 URI 授权，不纳入通用运行时权限。

## 实现路线

| 能力 | 实现 |
|---|---|
| 麦克风状态查询 | Qt `QMicrophonePermission` |
| 麦克风权限申请 | Qt `QCoreApplication::requestPermission()` |
| 摄像头状态查询 | Qt `QCameraPermission` |
| 摄像头权限申请 | Qt `QCoreApplication::requestPermission()` |
| 首次拒绝后的再次申请 | Qt OHOS 后端调用 `requestPermissionOnSetting()` |
| 显式打开权限设置 | entry 调用 API 22 `openPermissionOnSetting()` |
| 权限静态声明 | HAP `module.json5` |

Qt OHOS 后端将以上权限映射为：

| Qt 权限 | HarmonyOS 权限 |
|---|---|
| `QMicrophonePermission` | `ohos.permission.MICROPHONE` |
| `QCameraPermission` | `ohos.permission.CAMERA` |

## 状态映射

| Qt 状态 | Telegram 状态 | 行为 |
|---|---|---|
| `Granted` | `Granted` | 继续录音、通话或摄像头流程 |
| `Undetermined` | `CanRequest` | 调用 Qt 权限申请 |
| `Denied` | `Denied` | 停止当前流程并允许引导到系统设置 |

HarmonyOS 的 Qt 权限查询后端无法同步区分“首次未申请”和“已经拒绝”。两种情况
都会表现为 `Undetermined`。区别由后续申请结果中的 `dialogShownResults` 判断：
系统不能再次显示首次授权框时，Qt 自动调用权限设置授权接口。

## HAP 声明

麦克风和摄像头均以 `inuse` 声明，使用 Ability 为 `QAbility`。权限理由在
base、英文和简体中文资源中分别维护。

仅在用户开始麦克风测试、发起通话、录制音频或启用摄像头时申请权限，不在
应用启动时预先申请。

## 文件权限

文件打开和保存继续使用 Qt OHOS `QFileDialog` 后端映射的
`DocumentViewPicker`。Picker 返回的 URI 携带临时授权，持久访问使用现有
`ohos.permission.FILE_ACCESS_PERSIST` 和 Qt FileShare 能力。

文件选择不申请全局存储权限，也不复用麦克风、摄像头的 `QPermission` 路线。

## 限制

- Qt 公共 `QPermission` 没有显式打开某项权限设置的接口，因此该能力保留在
  entry 平台桥。
- Qt 不提供通知权限类型，通知继续使用 Notification Kit。
- Qt 不向 Telegram 提供持续的 HarmonyOS 权限变化事件；使用功能前应重新查询。
- 当前实现不包含定位、屏幕录制、系统全局麦克风/摄像头开关和受限 ACL 权限。
- 权限通过只代表系统授权完成，不代表 WebRTC 音频设备、摄像头捕获等功能后端
  已经完成。

## 真机验证

| 场景 | 状态 |
|---|---|
| 首次申请麦克风并允许 | 待验证 |
| 首次申请麦克风并拒绝 | 待验证 |
| 再次申请麦克风并进入设置授权 | 待验证 |
| 外部撤销麦克风后重新查询 | 待验证 |
| 首次申请摄像头并允许 | 待验证 |
| 首次申请摄像头并拒绝 | 待验证 |
| 再次申请摄像头并进入设置授权 | 待验证 |
| 外部撤销摄像头后重新查询 | 待验证 |
| 麦克风测试权限流程 | 待验证 |
| 语音通话权限顺序 | 待验证 |
| 视频通话先麦克风后摄像头 | 待验证 |
