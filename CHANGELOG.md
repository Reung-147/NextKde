# NextKDE fork changelog

[简体中文](#定制分支变更记录)

Changes relative to upstream commit `61914e40`. Dates describe source changes, not release or installation dates.

## Unreleased — 2026-12-16

- **Login:** Start the KOS splash before the Plasma desktop to cover the previous wallpaper while the Shell loads.

## Unreleased — 2026-12-15

- **Desktop:** Open details from the top bar clock and activity widget. Clock and system widgets prefer the corresponding KDE app and fall back to details. Drag widgets across the available desktop in either mode; placement snaps to a grid that reserves space for the Dock. [Layout guide](docs/DesktopIcons.md)
- **Notifications:** Opening a popup or history entry now prefers an existing window and can restore an app from the tray. QQ focuses the window without reopening a conversation, so it may not select the exact chat.
- **Window buttons:** Choose an allowlist or the default blocklist in Settings. Native decorations outside the allowlist use monochrome buttons. App-drawn controls are unaffected. [Decoration guide](docs/NativeWindowDecoration.md)
- **Integration status:** The KWin effect probe now uses a bounded D-Bus call and decodes the reply as a string list.

## 定制分支变更记录

相对于上游提交 `61914e40` 的源码改动。日期不代表已发布或已安装。

### 未发布 — 2026-12-16

- **登录**：提前显示 KOS 启动画面，遮住主 Shell 加载期间短暂出现的 Plasma 旧壁纸。

### 未发布 — 2026-12-15

- **桌面**：点击顶栏时间或活动部件可查看详情。时钟和系统部件优先打开对应 KDE 应用，不可用时显示详情。普通和编辑模式均可跨桌面拖动部件，松手吸附到为 Dock 预留空间的网格。见[布局指南](docs/DesktopIcons.zh-CN.md)。
- **通知**：点击弹窗或历史记录优先聚焦已有窗口，也可从托盘恢复应用。QQ 只聚焦窗口，避免重复开窗，但不保证定位到具体会话。
- **窗口按钮**：设置中可选择白名单或默认的黑名单。白名单外的原生装饰窗口显示单色按钮，不影响应用自绘控件。见[装饰指南](docs/NativeWindowDecoration.zh-CN.md)。
- **接入状态**：KWin 效果探测改用有超时限制的 D-Bus 调用，按字符串列表解析返回值。
