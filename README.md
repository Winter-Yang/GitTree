# GitTree

**一个原生、完整、面向 macOS 的 Git 客户端。**

GitTree 把多个项目、多个工作树、提交图、文件差异和远端同步放在同一个窗口里。UI 参考本项目的交互原型与 SourceTree/Rebased 的成熟信息密度，使用 SwiftUI + AppKit 重新实现，而不是套一层网页。

**当前版本：1.0.11**

![GitTree 主界面](docs/screenshots/main-light.png)

## 为什么是原生

- **原生 macOS 体验**：SwiftUI 窗口、原生菜单、文件面板、术语与键盘交互。
- **Git 语义与命令行完全一致**：所有读写都调用系统 `git`，不实现“近似 Git”。
- **工作树是一等公民**：主工作区和外置工作树在同一窗口切换，各自拥有独立 HEAD、index、草稿和状态。
- **可审查的核心**：Git 解析、命令执行与 UI 分层，核心逻辑可在没有 UI 的情况下测试。

## 已实现

- 打开、克隆、初始化仓库；收藏与最近项目；窗口/项目恢复
- 多项目切换；工作树发现、切换、添加、移除、清理
- 侧栏 WORKSPACE 区提供文件状态/历史/搜索；下方直接显示本地分支树（按目录折叠）、标签、远端、已贮藏与更多
- 远端分支在“远端 → origin”下展开，不再混入本地分支区
- 工作树切换只加载状态与历史，不再触发全屏加载遮罩或重新读取共享 refs
- 文件状态：暂存/未暂存/未跟踪/冲突分组，单文件、单个 hunk、按更改块的暂存/取消暂存
- 提交：草稿按工作树保存、作者身份、修正提交、Signed-off-by 签收、提交并推送
- 提交历史：分支图、引用标签、文本/哈希/作者/日期/路径过滤、分页、多选提交
- 提交详情、变更文件树、并排/统一 Diff、二进制图片比较
- 多选提交：比较两个提交的文件与差异、按历史顺序批量拣选
- 分支、标签、远端管理；分支重命名、上游设置/移除；抓取、拉取（仅快进/合并/变基）、推送（含 force-with-lease、--tags、--all）
- 贮藏与 Shelf 浏览：文件列表、逐文件 Diff 预览、--keep-index 创建、--index 恢复暂存区、应用/弹出/删除
- 从贮藏创建新分支，自动恢复贮藏中的更改
- HTTPS 账户：macOS 钥匙串保存令牌，抓取/拉取/推送/克隆时按主机自动注入
- 打开仓库自动抓取；可配置后台静默抓取间隔，状态栏显示上次抓取时间与失败提示
- 认证只作用于网络操作，令牌不写入 Git 配置、仓库文件、状态文件或操作日志
- 合并（普通 / --no-ff / --squash）、变基/拣选/还原，冲突继续/中止/跳过
- 冲突版本预览：工作区（冲突标记）/ Base / 我的 / 对方，可直接选择解决或打开外部工具
- 逐块冲突解决：按冲突块选择我的/对方/两者/Base，应用后写入并暂存
- 文件内容搜索：literal 搜索已跟踪文本文件，支持大小写/全词，结果可打开带行高亮的文件查看器
- 文件历史：专用过滤标识、跟随重命名，提供清除过滤回到全量历史
- 重置当前分支到任意提交：软重置 / 混合重置 / 硬重置
- 外部 Diff / 合并工具：可配置任意 .app 或可执行文件，从 Diff 菜单和冲突行启动
- 更新检查：稳定/预览通道、启动时检查、版本比较、发行说明与安装包下载入口
- SSH：可指定私钥路径，Git/克隆统一注入 GIT_SSH_COMMAND；支持原生密码/口令提示（不落盘），密码也可由 ssh-agent 管理
- 多账户：同一主机可保存多个 HTTPS 账户并指定默认账户；支持编辑账户，或用指定仓库 URL 测试表单凭据
- 托管集成：GitHub / GitLab / Bitbucket 一键打开仓库或创建 Pull Request 页面（浏览器发起，不含 OAuth）
- Git LFS：检测安装、初始化、追踪模式、文件列表、fetch/pull/prune、锁定/强制解锁
- Reflog 浏览：查看 HEAD 移动记录，并可查看、重置或从旧提交新建分支
- 交互式变基：拖拽手柄重排、上移/下移、修改说明（reword）、删除、squash/fixup 提交，自动贮藏工作区更改
- Bisect：用 good/bad 标记二分定位引入问题的提交，支持跳过与重置
- 提交签名状态：日志行徽标、详情页签名有效性与签名者，支持 GPG/SSH 签名验证结果
- 提交签名方式：跟随 Git 配置 / 强制签名 / 不签名，可逐次提交覆盖
- 提交备注：查看/添加/编辑/删除 Git notes，可推送/抓取 refs/notes/commits
- 完整仓库备份：git bundle 导出、校验、从备份恢复为新仓库
- 清理未跟踪：预览 git clean 结果，可选包含 .gitignore 忽略文件，二次确认后删除
- 收藏：星标收藏当前仓库，仓库浏览器支持自定义分组、移动收藏与最近项目
- 多窗口：⌘N 新建独立窗口，每个窗口拥有自己的仓库/工作树上下文与命令目标；操作记录合并、设置跨窗口广播
- 键盘与无障碍：侧栏/工具栏/日志/提交/详情/Blame/Diff 面板焦点分区；提交行可键盘激活；标签页 ⇧⌘] / ⇧⌘[ 切换、⇧⌘W 关闭；⌘F 聚焦搜索、⌃⌘M 聚焦提交说明、⌥⌘S/U 暂存/取消全部；图标控件补充 accessibilityLabel
- 侧栏采用 SourceTree 式扁平布局：WORKSPACE 导航、分支、标签、远端、已贮藏、更多依次排列，不再使用工作树卡片背景
- 中央文件状态视图：按冲突/已暂存/未暂存/未跟踪分组展示，支持点击查看差异、暂存/取消暂存与放弃工作区更改
- 独立搜索视图：按提交说明/哈希、作者、路径搜索，结果可直接选中查看详情；顶部搜索、⌘F 与 WORKSPACE 搜索入口统一打开该页面
- 侧栏统一使用系统默认字体与主文字色；当前分支仅用蓝点强调，其它分支不显示图标；选中入口使用统一中性底色
- Diff 长行支持横向滚动，不再被右侧边界截断
- 环境检查：首次使用前检查 Git、提交身份、默认目录、SSH 私钥与 HTTPS 账户，并可跳到对应设置
- 应用内帮助：可搜索的常用工作流说明，直接跳到环境检查、账户、克隆、冲突、Reflog、LFS、Bisect 等功能入口
- 命令面板（⌘⇧A）：搜索并执行仓库切换、提交、抓取、分支、LFS、Git Flow、设置等操作
- 操作中心、错误提示、深浅色主题、可调整三栏布局
- 失败操作可在操作记录中重试：抓取、拉取、推送、克隆、子模块、LFS、贮藏/Shelf 与自定义操作
- 设置窗口（通用、账户、提交、Diff、Git、自定义操作、更新、高级）与仓库设置（提交模板、远程仓库、安全、高级、Hooks、配置文件）

## 构建

需要 macOS 14+ 与 Xcode 15+。

```sh
git clone git@github.com:Winter-Yang/GitTree.git
cd GitTree
swift build
swift test
./scripts/build-app.sh debug
open build/GitTree.app
```

生成可分发 DMG：

```sh
./scripts/build-dmg.sh
# build/GitTree.dmg
```

本地脚本使用 ad-hoc 签名，便于直接运行；对外分发仍需要 Developer ID 签名与 Apple 公证。

开发时直接打开一个仓库：

```sh
swift run GitTree --open /path/to/repo
```

## 截图

| 主界面（浅色） | 主界面（深色） |
| --- | --- |
| ![](docs/screenshots/main-light.png) | ![](docs/screenshots/main-dark.png) |

| Blame | Shelf |
| --- | --- |
| ![](docs/screenshots/blame.png) | ![](docs/screenshots/shelf.png) |

| 交互式变基 | 行级暂存 |
| --- | --- |
| ![](docs/screenshots/rebase.png) | ![](docs/screenshots/linestage.png) |

| 贮藏浏览 | Shelf 详情 |
| --- | --- |
| ![](docs/screenshots/stashes.png) | ![](docs/screenshots/shelf-detail.png) |

| 多选提交 | 比较提交 |
| --- | --- |
| ![](docs/screenshots/multiselect.png) | ![](docs/screenshots/compare.png) |

| 重置分支 | Reflog |
| --- | --- |
| ![](docs/screenshots/reset.png) | ![](docs/screenshots/reflog.png) |

| 外部工具 | 更新 |
| --- | --- |
| ![](docs/screenshots/external-tools.png) | ![](docs/screenshots/updates.png) |

| SSH |
| --- |
| ![](docs/screenshots/ssh-settings.png) |

| Git LFS | LFS 锁定 |
| --- | --- |
| ![](docs/screenshots/lfs.png) | ![](docs/screenshots/lfs-locks.png) |

| 贮藏选项 |
| --- |
| ![](docs/screenshots/stash-options.png) |

| 子模块 | 添加子模块 |
| --- | --- |
| ![](docs/screenshots/submodules.png) | ![](docs/screenshots/add-submodule.png) |

| Git Flow | 命令面板 |
| --- | --- |
| ![](docs/screenshots/gitflow.png) | ![](docs/screenshots/command-palette.png) |

| Bisect | 提交签名 |
| --- | --- |
| ![](docs/screenshots/bisect.png) | ![](docs/screenshots/signature.png) |

| 文件搜索 | 文件历史 |
| --- | --- |
| ![](docs/screenshots/file-search.png) | ![](docs/screenshots/file-history.png) |

| 文件状态视图 | 搜索提交 |
| --- | --- |
| ![](docs/screenshots/working-copy.png) | ![](docs/screenshots/search-view.png) |

| 收藏分组 |
| --- |
| ![](docs/screenshots/bookmark-groups.png) |

| Pull Request | 克隆连接测试 |
| --- | --- |
| ![](docs/screenshots/pull-request.png) | ![](docs/screenshots/clone-test.png) |

| 提交备注 | 备注同步 |
| --- | --- |
| ![](docs/screenshots/commit-note.png) | ![](docs/screenshots/note-sync.png) |

| 清理未跟踪 |
| --- |
| ![](docs/screenshots/clean.png) |

| 环境检查 | 帮助 |
| --- | --- |
| ![](docs/screenshots/environment-check.png) | ![](docs/screenshots/help.png) |

| 键盘快捷键 |
| --- |
| ![](docs/screenshots/shortcuts.png) |

| Hooks |
| --- |
| ![](docs/screenshots/hooks.png) |

| 账户与钥匙串 | 设置 |
| --- | --- |
| ![](docs/screenshots/accounts.png) | ![](docs/screenshots/settings-light.png) |

| 欢迎 / 仓库浏览器 | 冲突处理 |
| --- | --- |
| ![](docs/screenshots/welcome-light.png) | ![](docs/screenshots/conflict.png) |

| 工作树管理 |
| --- |
| ![](docs/screenshots/worktrees.png) |

## 架构

```
Sources/
  GitTreeCore/          无 UI 的 Git 核心
    GitRunner.swift     git 进程执行、超时、取消、环境隔离
    GitParser.swift     porcelain v2 / log / refs / patch 等解析
    GitRepository.swift 仓库、工作树、状态、历史、详情、引用
    GitMutations.swift  暂存、提交、分支、合并、远端、工作树、子模块
    DiffService.swift   Diff、图片差异、hunk/按行补丁
    BlameService.swift  Blame 与逐行归属
    GitCloneService.swift 克隆进度与取消
    RepositoryWatcher.swift FSEvents 文件监听
    OperationCancellation.swift 运行中 Git 进程取消
    OperationGate.swift   仓库级写操作串行化
    RebaseService.swift   交互式变基计划与执行
    Models.swift        跨层数据模型
    StateStore.swift    应用状态与偏好持久化
  GitTree/              SwiftUI 界面
    AppModel.swift      页面状态、命令编排、任务记录
    Views/              主窗口、日志图、Diff、提交面板、设置与对话框
Tests/                  解析器与真实 Git 仓库集成测试
```

Git 命令通过 `Process` 执行，统一使用 NUL 分隔输出解析，避免路径中的空格、中文和换行造成错配。写操作在 UI 层通过操作记录呈现；冲突、认证失败和非快进推送都会保留本地提交并提供下一步。

## 测试

```sh
swift test
```

测试在临时目录创建真实仓库，覆盖：状态/暂存/提交、提交模板读取、分支重命名/上游设置/移除、squash 合并、Bisect 定位首个坏提交、SSH 签名提交与签名状态解析/逐次覆盖、SSH askpass 密码与主机密钥拒绝、多账户默认选择、托管 URL 解析与 PR 链接构造、克隆连接测试与分支计数、环境检查、收藏分组持久化/旧状态兼容、提交备注增删改查与 push/fetch 同步、git clean 预览/包含忽略文件/清理、冲突三阶段读取与逐块解决、文件内容搜索与文件查看器、文件历史重命名跟随、1000 提交分页、分支/标签/日志过滤、Diff/丢弃、工作树、贮藏 keep-index/apply-index 与 Shelf（含从贮藏建分支）、子模块添加/移除、Git Flow 初始化/feature/release 完成、补丁导出/回放、归档导出、bundle 备份/校验/克隆、Hook 安装/可执行位切换、SSH 命令转义、hunk/按行暂存、远端 push（含 tags/all）/fetch/pull、作者身份读取、合并冲突继续/中止、软/混合/硬重置、Reflog、外部工具版本快照、Git LFS 追踪/文件列表/锁定（本地模拟服务器）、更新版本比较与发行解析、Blame、文件监听、克隆进度、Git 进程取消、交互式变基、提交比较与批量拣选、Git askpass 凭据注入。

## 认证

- HTTPS 账户在设置 → 账户中添加，主机与用户名保存在应用状态，密码/令牌只写入 macOS 钥匙串。
- 抓取、拉取、推送、克隆时按远端 URL 的主机匹配凭据，通过临时 GIT_ASKPASS 脚本注入，脚本同时校验提示中的主机，避免把凭据发给其它主机。
- SSH 地址继续使用系统 ssh-agent 与 ~/.ssh；GitTree 不读取或导出私钥。需要 passphrase/密码时通过原生对话框询问，只传给 ssh，不落盘；未知主机密钥不会被自动接受。
- 本地开发构建因临时签名变化，macOS 可能在读取钥匙串时请求授权；正式签名发布后会使用稳定的代码签名。

## 已知边界 / 路线图

- 本地构建为 ad-hoc 签名；对外分发需要 Developer ID 签名、公证与稳定更新源。
- 托管服务目前只打开浏览器 PR 页面，不接管 OAuth、在线 PR 审查或服务端仪表盘。
- 超大仓库（约 10 万提交、数十工作树）的目标性能门槛仍需在更大夹具上持续测量。
- 词级 Diff、语法高亮与独立三方合并编辑器不在当前范围。
- 复杂 SSH 代理/多跳配置与多主机凭据代理未做专门向导。
- 无障碍覆盖了主要流程，但尚未做完整 VoiceOver 回归。
- Mercurial 等非 Git VCS、Git Flow support 分支不在范围内。

## License

MIT © 2026 Winter Yang