# NextKDE 定制分支架构导航

本分支面向 Arch Linux 上的 KDE Plasma 6 / Wayland，沿用 NextKDE 的 Quickshell、Qt 6、C++20 和 Go 架构。
这里说明代码归属和需要保留的行为；具体接口以[平台契约](shared/contracts/platform.v1.md)和[专题文档](docs/README.zh-CN.md)为准。
变更摘要见 [CHANGELOG.md](CHANGELOG.md)。

## 目录与职责

| 目录/入口 | 职责与阅读入口 |
| --- | --- |
| `shell/shell.qml` | Quickshell 根入口，固定状态目录并创建 `DesktopEnvironment` |
| `shell/desktop/DesktopEnvironment.qml`、`shell/desktop/modules/` | Shell 组合、各 UI 功能及 Settings `IpcHandler` 端点 |
| `shell/desktop/modules/platform/` | `JsonlClient.qml` 传输及 `PlatformClient.qml`、`DataClient.qml` 服务适配 |
| `shell/native/` | `SurfaceShape`、可选 `Spatial3D` 原生 QML 插件 |
| `platform/src/daemon/` | `kos-platform`：网络、音频、蓝牙、显示、窗口、文件、剪贴板、会话、主题、快捷键等实时接入 |
| `services/data-service/` | Go `kos-data-service`：指标、活动历史、桌面文件快照/布局、天气缓存；见 [数据架构](docs/DataServiceArchitecture.md) |
| `apps/settings/` | 独立 Qt Quick Settings；`src/` 为原生桥接，`pages/` 为设置页；见 [后端边界](apps/settings/src/README.md) |
| `apps/lockscreen/`、`apps/sddm/` | 本仓库保留的锁屏与 SDDM 主题 |
| 独立应用仓库（本仓库之外） | NextKde/kos-apps 负责日历（含待办/PIM）、计算器、天气；NextKde/ListenFree 负责播放器；旧内置应用源码已移除，见 [应用指南](apps/README.zh-CN.md) 与 [PIM](docs/PimArchitecture.md) |
| `services/ai/` | 可选本地推理库与 `kos-ai-worker`，由平台监管，使用 ONNX Runtime/OpenCV；见 [深度引擎](docs/DepthEngine.md) |
| `shared/qml/`、`shared/Icons/`、`shared/contracts/` | 共享控件、外观/i18n/资源与版本化契约；部分 QML 适配器依赖 Quickshell，不能全部当作应用安全组件 |
| `kwin/` | Glass、Dock 动画、输入桥、窗口桥、装饰、舞台动画等独立 KWin 插件/资源 |
| `packaging/`、`cmake/`、`flake.nix` | systemd/desktop 模板、构建辅助及 Nix 配置 |
| `tools/` | `kosctl` 生命周期入口、源码选择、部署、依赖与验证工具 |
| `tests/`、模块内 `tests/`、`.github/` | 回归测试、CTest 注册清单、CI 与发布检查 |

## 进程与通信

```text
Settings UI → SettingsBridge → ShellIpcClient → Shell IpcHandler
Shell UI → PlatformClient → kos-platform → KDE/KWin/NetworkManager/PipeWire/BlueZ
         → DataClient     → kos-data-service → 指标/历史/桌面快照/共享天气
kos-platform → kos-ai-worker → 本地模型推理（可选）
独立 Calendar 应用 → kos-pim-service（外部应用所有、按需激活）
```

- `kos-shell.service` 通过 `Wants` 拉起短时的 `kos-splash.service`。同一登录事务中，启动画面在 KWin 之后、Plasma 桌面之前等待各输出首帧，启动超时为 3 秒。保留主 Shell 在 plasmashell 之后启动的顺序，启动画面失败不得阻断桌面。
- `kos-shell.service`、`kos-platform.service`、`kos-data.service` 是 systemd 用户服务。Shell 必需平台服务，并期望数据服务可用；用户 unit 随图形会话管理。模板见 `packaging/systemd/` 及 `services/data-service/systemd/`。
- Shell 到平台/数据服务使用 `$XDG_RUNTIME_DIR/kos-platform.sock` 和 `$XDG_RUNTIME_DIR/kos-data.sock`，UTF-8 JSON Lines。请求携带 `version/requestId/operation/payload`，响应通过 `requestId` 匹配，成功为 `ok/result`，失败为 `ok/error`；事件独立于请求。契约见 [platform.v1](shared/contracts/platform.v1.md)、[契约索引](shared/contracts/README.md)。
- `JsonlClient` 统一有界队列、超时及重连；两个服务各自管理连接/待处理表。读请求可按策略排队，断连写入快速失败，避免重连回放陈旧动作。
- 平台 `PlatformServer.cpp` 管分帧、分发、连接与缓存；`PlatformServer*.cpp` 按能力实现同一服务器的私有处理方法，不引入第二套 socket 或服务注册层。`org.kos.Platform` `/Platform` 是内部 KWin 桥，不是 Shell 公共接口。
- Go 服务按文件拆分职责，保持一个 `main` 包及统一 `Service` 状态所有权；持久化与订阅写入串行化，防止状态代际和 JSONL 消息交错。
- Wayland surface shape 契约位于 `shell/native/surface-shape/kos-surface-shape-v1.xml`，文件名含 v1，客户端与 Glass 服务端必须按协商能力使用，细节见 [窗口外观](docs/WindowAppearance.zh-CN.md)。

## Settings 与“接入状态”修复

`SettingsBridge` 保留稳定 QML facade；Desktop/Appearance/Wallpaper/Scheduling 各 cpp 按功能实现同一 facade。`ShellIpcClient` 管异步进程通信、候选会话、重试和 watchdog；`SettingsProbeTasks` 管后台探测与 UI 线程交付，析构时请求中断并等待工作线程退出。

“接入状态”调用链：

1. `apps/settings/pages/IntegrationStatusPage.qml` 调用 `integrationSnapshot()`，在页面可见时定时刷新。
2. `SettingsBridgeDesktop.cpp` 请求 Shell `integration-status snapshot`。
3. `shell/desktop/DesktopEnvironment.qml` 返回 Shell 就绪、平台/数据连接、输出与桌面组件状态；它反映活动连接，不是安装文件是否存在。
4. `SettingsBridge.cpp` 的响应/错误分发启动 `startIntegrationProbe()`；后台补充通知服务归属、KWin 效果加载状态，最终发出 `integrationSnapshotChanged`。

**当前源码的有限例外**：Settings 后端已有只读 D-Bus 与 `/proc` 探测，上游“所有接入经 Shell/平台”的概述没有完整描述该例外。应保留既有行为；新桌面控制能力仍归平台服务，不从此推导可以在 QML 增加直连。

`SettingsBridgeDesktop.cpp` 使用 `boundedBusCall` 读取 `org.kde.KWin` 的 `/Effects` 对象上
`org.kde.kwin.Effects.loadedEffects` 属性，通过 `QDBusReply<QDBusVariant>` 检查响应，再用
`qdbus_cast<QStringList>` 解包。探测失败与效果未加载都可能使相应的 `*Loaded` 字段为 false；
不要仅凭该字段判断插件是否安装。

## 状态、构建与部署边界

- Shell 状态固定于 `$XDG_STATE_HOME/quickshell/kos`；数据服务保留 `$XDG_STATE_HOME/quickshell/shell-data-service`，常见 XDG 默认根为 `~/.local/state`。源码/安装启动不得产生另一份用户状态。
- 独立应用经 `ApplicationPreferences` 使用 `QSettings("NextKde", "KosApplications")`；与 Shell 外观尚未自动同步。已有 `KOS_APPEARANCE/KOS_MATERIAL/KOS_ACCENT` 环境覆盖不等于已实现双向同步。
- 顶层 `KOS_BUILD_PLATFORM` 和 `KOS_BUILD_KWIN_PLUGINS` 默认 ON。已移除的应用开关 ON 会报迁移错误；`KOS_FLATPAK_SUPPORT` 默认 AUTO。`KOS_BUILD_SPATIAL=OFF/AUTO/ON` 控制推理/空间能力，当前默认 OFF。
- `CMakePresets.json` 仅保留核心 `debug/release`，前者关闭 KWin 插件、后者打开。应用预设已移除。应用兼容安装入口默认使用 GitHub Release 签名 Flatpak 包，显式 `--backend=source` 才选源码；见 [签名目录](docs/app-store/SignedCatalog.zh-CN.md)。
- `tools/kosctl` 管安装/启动/开发/卸载；`tools/release/source-release.py` 管源码选择；`tools/deploy/deploy-runtime.py` 管运行树部署。源码选择、安装、启动分别处理，不能仅切换源码就声称桌面更新完成。
- 核心产品通常安装到 `~/.local`、Shell 到 `~/.config/quickshell/kos`，系统 KWin 插件涉及系统目录；不能仅从 CMake 的 `/usr` 前缀推出全部文件的安装位置。
- `install` 按现有设计部署并启用服务，不重启当前会话；`start` 应用服务变更；KWin 二进制仍需重新登录/重启。`dev` 使用源码 Shell 与已安装服务，混用版本不构成最终验收。

## 桌面部件与顶栏时间

- `DeskCenterWindow` 使用可用桌面的十列网格，移动和缩放共用碰撞检查。根据 Dock 实际停靠边和厚度预留空间，隐藏 Dock 时保持布局稳定。文件列独立，右侧部件可能覆盖图标。
- `DeskCenterConfigService` 将旧 `freePositionsJson` 投影到网格，提交后按实例移除旧值并保存 `positionsJson`。不要在读取时清除旧布局。
- 系统与时钟优先通过应用服务打开对应 KDE 应用，不可用时与活动部件、顶栏日期共用 `WidgetDetailsPopup`。其余包保留自有动作。桌面和顶栏分别使用常驻窗口，外部按下、切窗或锁屏时关闭详情。见[桌面图标与部件](docs/DesktopIcons.zh-CN.md)。

## 通知点击

- 弹窗与历史共用 `NotificationOpenController.qml`。正文和打开类动作先由 `NotificationActivation.mjs` 按桌面标识、图标、应用名匹配窗口，同级优先请求注意的窗口。非打开动作直接交给应用。
- 已有窗口由 `WindowService` 激活，确认聚焦后重新查找有效动作。QQ 只聚焦，避免重复开窗，但不能保证定位到具体会话。
- 无匹配窗口时优先尝试唯一且支持主操作的托盘项，再考虑有效通知动作或可显示的桌面条目。托盘指令发出不等于恢复成功。`NotificationRestoreService` 跨通知销毁保留身份，最多等待三秒匹配新窗口，新请求取消旧等待。

## 窗口按钮应用名单

Settings 的 WindowSettings 以文件锁和 QSaveFile 修改 ~/.config/kos/window-buttons.json，通知 kos_bridge 重新读取。buttonListMode 缺省 blocklist，保留原 apps.*.showButtons 逻辑。allowlist 使用独立 buttonAllowlist 数组，缺失时由 kwin/common/buttonallowlist.h 提供六个初值，空数组永久为空。按大小写匹配完整窗口类或空格分隔的字段，沿用运行应用 windowClasses。白名单模式保留应用几何但忽略应用级 showButtons，名单外禁止强制浮层和协作接管。手写规则和已存隐藏仍可限制名单内浮层。kos_decoration 为名单外服务端装饰窗口提供单色按钮。GTK/Firefox 主题及应用自绘不受控制。详见[原生装饰](docs/NativeWindowDecoration.zh-CN.md)和[协作式按钮](docs/CooperativeWindowControls.zh-CN.md)。
