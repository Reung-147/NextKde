# NextKDE 定制分支协作指南

本分支面向 Arch Linux 上的 KDE Plasma 6 / Wayland。保持上游协议和数据兼容，不把特定机器的安装方式写成项目默认行为。

## 开始任务

1. 阅读 [架构导航](ARCHITECTURE.md)、[分支变更](CHANGELOG.md)。若根目录有本地 `PROGRESS.md`，先核对未完成事项、现有部署和需保留的修改；新克隆无需创建该文件。
2. 阅读 [项目上下文](PROJECT_CONTEXT.zh-CN.md)、[贡献规范](CONTRIBUTING.zh-CN.md)、[开发指南](docs/Development.zh-CN.md)。从 [文档索引](docs/README.zh-CN.md) 找到对应契约和专题，检查目标目录的指令、模块 README、实现、调用者、构建安装入口及测试。
3. 用 `git status --short`、`git diff`、`git diff --cached`、`git branch --show-current`、`git rev-parse HEAD`、`git remote -v` 确认基线。不要假设远端是某个特定 fork。保留工作树、暂存区、忽略文件和已有构建目录。

## 实现约束

- Shell 负责呈现，平台服务负责桌面接入，数据服务负责指标、历史、快照与共享天气。新接入扩展[版本化契约](shared/contracts/platform.v1.md)，考虑超时、断连和错误返回。不要在 QML 新增系统命令调用。
- Settings 是独立进程，不导入 Shell UI。保留 SettingsBridge 的 QML 接口、线程归属、有限重试和退出清理。已有只读探测不授权新增直连。共享可移植组件不依赖 `shell/desktop`。
- 保持状态根目录和迁移兼容。新增资源检查 `qmldir`、CMake 和部署路径。标准应用已拆仓，见[应用指南](apps/README.zh-CN.md)，不要复用旧应用构建缓存。
- 保留 `tools/kosctl` 的特权暂存、所有权和权限检查及条件 SELinux 重标记。不得向运行中的 KWin 热替换插件。
- 沿用模块命名与格式，修改限于当前任务。不要擅自重置、暂存用户改动、切换版本、清理目录或修改远端。

## 验证与交接

- 默认遵循开发指南的 VM/CI 要求。本机验证须有用户针对当前环境的明确授权；历史记录不向其他环境授予权限。优先使用独立构建目录、隔离配置与私有图形会话，只清理本次测试进程。测试授权不包含安装、重启服务、注销或发布。
- 按改动范围执行 `tools/run-tests.sh` 相关层及契约检查。UI 验收要求见开发指南。文档执行 `python3 tools/ci/check-docs.py`，检查未暂存与已暂存差异的空白。报告实际环境、基线、命令、结果、跳过项和限制，不以缓存代替验证。
- 改动职责或约束时更新架构导航或本指南；用户可见变化写入分支变更。同步维护权威文档及已有译文。共享文件不记录个人授权、机器路径、账户信息或会话日志。
- 若有本地 `PROGRESS.md`，重要任务结束前用中文记录日期、改动路径、验证、阻塞和下一步，区分源码、提交、部署和运行验证。该文件禁止提交。
- 仅在获得授权后提交或推送。显式暂存所需路径，复核 `git diff --cached`，不要使用 `git add .`、`git commit -a` 或强制添加被忽略的文件。
