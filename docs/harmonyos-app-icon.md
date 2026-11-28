# HarmonyOS 应用图标

## 规范

HarmonyOS 要求应用图标是**分层资源**：前景层 + 背景层，各 1024×1024 PNG。
系统负责生成遮罩圆角、主题换肤和 PC 端停靠栏的视差阴影，所以资源本身
必须是正方形、不切圆角、不加透明内边距。

- 背景层：1024×1024，不允许含透明像素，光源自上而下、上浅下深。
- 前景层：1024×1024 透明画布，图形居中度控制在画布中部 450~512 px
  的内容框内，避免靠近四角被遮罩裁切。
- 参考：<https://developer.huawei.com/consumer/cn/doc/design-guides/application-icon-0000001953444009>

## 资源位置

| 位置 | 文件 | 说明 |
|---|---|---|
| `harmonyos/entry/src/main/resources/base/media/` | `background.png`、`foreground.png`、`layered_image.json` | 入口 UIAbility 图标，桌面实际使用这一份 |
| 同上 | `startIcon.png` | 启动窗口图标（288×288 圆角方块） |
| `harmonyos/AppScope/resources/base/media/` | `background.png`、`foreground.png`、`layered_image.json` | app.json5 回退图标，与模块目录同名同内容 |

`module.json5` 的 `icon` 指向 `$media:layered_image`、`startWindowIcon`
指向 `$media:startIcon`；`app.json5` 的 `icon` 同样指向 `$media:layered_image`。

构建时 AppScope 资源会合入模块并覆盖同名文件，两处内容一致，因此不会有差异。
两份都保留是为了满足「应用图标资源必须为分层资源」的审核要求，也避免
不同系统界面取到旧的单层图标。

## 生成

```bash
python3 scripts/harmony/make-app-icons.py
```

脚本读取 `Telegram/Resources/art/icon512@2x.png`（官方 1024 图标）：

- 背景：沿图标中轴对圆内像素做线性拟合，得到纵向渐变（顶部约
  `rgb(49,169,229)`、底部约 `rgb(7,125,184)`），铺满 1024 画布。
- 前景：用红色通道相对背景色的比例还原纸飞机的抗锯齿 alpha，重绘为
  纯白，缩放到 512 px 宽，并保留原图标的视觉重心偏移（包围盒中心
  `477, 542`，比几何中心略偏左、偏下）。
- 启动图标：288×288、圆角半径 63 的方块，蓝底 + 纸飞机。

替换图标只需替换源图或调整脚本里的 `FOREGROUND_WIDTH` /
`FOREGROUND_CENTER` 常量后重新运行。

## 验证

```bash
hdc shell bm dump -n org.telegram.desktop | grep -i iconPath
unzip -l harmonyos/entry/build/default/outputs/default/entry-default-signed.hap | grep media
```

期望看到 `$media:layered_image`、`$media:startIcon`，以及 HAP 内
`resources/base/media/{background,foreground}.png`。桌面、开始菜单、
设置里的应用列表和通知都使用同一份分层资源。
