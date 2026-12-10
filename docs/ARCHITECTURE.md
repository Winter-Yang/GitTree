# GitTree 架构说明

## 分层

| 层 | 位置 | 职责 |
| --- | --- | --- |
| Git 进程层 | `GitTreeCore/GitRunner.swift` | 发现 `git`、构造环境、执行命令、超时与取消、返回原始字节 |
| 解析层 | `GitTreeCore/GitParser.swift` | NUL 分隔的 porcelain 输出、提交、引用、工作树、配置、patch |
| 仓库层 | `GitTreeCore/GitRepository.swift` | 打开仓库、共同 Git 目录、工作树、状态、历史、详情、引用 |
| 变更层 | `GitTreeCore/GitMutations.swift` | 暂存与丢弃、提交、分支、合并/变基、远端、贮藏、工作树、冲突 |
| Diff 层 | `GitTreeCore/DiffService.swift` | 文本 Diff、图片 Diff、hunk 补丁构造 |
| 监听层 | `GitTreeCore/RepositoryWatcher.swift` | FSEvents 监听 common dir 与所有 checkout，去抖并分类 |
| 状态层 | `GitTree/AppModel.swift` | SwiftUI 可观察状态、读取缓存、任务记录、UI 编排 |
| 视图层 | `GitTree/Views/` | 主窗口、提交面板、日志图、详情、Diff、设置与对话框 |

## 关键约定

### 工作树身份
- 仓库身份使用 `--git-common-dir`，同一仓库的多个工作树共享它。
- 当前 checkout 使用 `--absolute-git-dir`；状态、HEAD、index、冲突状态都绑定到 checkout。
- 左侧主工作区和外置工作树只是不同 checkout；切换会重建当前读取上下文，草稿以工作树路径分别保存。

### Git 输出
- 所有路径通过 `-z`/NUL 解析，路径可以包含空格、中文和换行。
- 日志用 `%x1f` 作为字段分隔，`git log -z` 作为记录分隔；提交说明中的 NUL 由 Git 禁止。
- 配置用 `git config --list --show-scope --show-origin -z`，每项为 scope / origin / key\nvalue。
- 状态使用 porcelain v2；重命名会额外读取原路径 token。

### 子模块

- 子模块读取来自 `git submodule status --recursive`，URL 来自仓库配置。
- 添加使用 `git -c protocol.file.allow=always submodule add`，支持 HTTPS 凭据注入；移除执行 deinit 与 git rm，并清理 .git/modules。
- 更新/同步复用统一操作门；变更后的 .gitmodules/gitlink 由用户提交。

### Shelf

- Shelf 使用 `git stash push` 创建内容，然后将其提交移动到 `refs/gittree/shelves/<id>` 并立即从 stash 列表移除。
- 元数据（标题、说明、来源工作树、文件数、时间）保存在应用状态；恢复使用 `git stash apply <ref>`。
- 应用成功后保留记录，弹出成功后删除引用；发生冲突时保留 Shelf，交给提交面板处理冲突。
- Shelf 和普通 stash 的列表、入口和语义相互独立。
- 从贮藏创建分支使用 `git stash branch <name> <selector>`，成功后贮藏自动移除。

### Reflog

- 读取 HEAD 的 reflog（最多 200 条），解析 selector 中的 unix 时间、动作、作者与提交哈希。
- 对话框支持搜索、刷新，并把条目作为普通提交继续查看详情。
- 可对任意 reflog 提交执行重置或在旧提交上新建分支，从而恢复硬重置/变基前的状态。
- Reflog 只覆盖 HEAD，不改变引用日志本身；对象由 Git 自身保留。

### 推送范围

- PushOptions 支持普通分支、--tags、--all 与 force-with-lease；--tags 可与分支 refspec 同时使用。
- 推送 UI 提供"同时推送所有标签"和"推送所有本地分支"；--all 时目标分支与设置上游不生效并给出提示。
- 推送仍按源分支与目标分支显式构造 refspec，不使用隐式 push.default。
- 推送失败区分非快进、认证失败与一般错误；本地提交始终保留。

### 贮藏暂存区选项

- 创建贮藏支持 --keep-index：暂存区更改保留在工作区，未暂存更改进入 stash。
- 应用/弹出支持 --index：恢复 stash 时的暂存区状态；UI 以“恢复暂存区”复选框控制。
- 两个选项都通过统一操作门执行，失败会保留原 stash 并显示 Git 错误。
- 测试覆盖 keep-index 后暂存状态保留、apply-index 后 staged/unstaged 状态恢复。

### 文件历史

- showFileHistory 设置 path 过滤并切回 Log；LogQuery path 非空时使用 git log --follow，因此重命名前的提交也会出现。
- 日志头部显示“文件历史 + 文件名 + 跟随重命名”标识，可一键清除 path 过滤回到普通历史。
- 点击侧栏“历史”会清除 path 过滤，避免文件历史状态泄漏到普通日志。
- 测试覆盖 old.txt 重命名为 new.txt 后再修改，历史仍包含三个提交。

### 文件内容搜索

- 使用 git grep --fixed-strings --max-count=100，只搜索工作树已跟踪文本文件；-z 输出按 NUL 分隔路径/行号/行文本。
- 支持大小写与全词选项；结果上限 1000，错误进入面板。
- 结果行打开文件查看器：行号 + 等宽文本、目标行高亮、水平/垂直滚动，20k 行上限；二进制或 >2MB 文件给出明确提示。
- 查看器可直接打开默认编辑器或 Finder。

### 逐块冲突解决

- 从工作区文件解析 <<<<<<< / ||||||| / ======= / >>>>>>> 标记，支持 Git merge 与 diff3 风格。
- 解析为文本段与冲突块；每个冲突块保留 ours/theirs/base 行，选择 ours/theirs/both/base 后重建文件。
- 应用时保留原文件权限，写入工作区后执行 git add 标记冲突已解决。
- UI 每块并排显示两侧内容，必须为所有块选择后才能应用；无冲突标记或二进制文件给出明确提示。

### 冲突版本预览

- conflictVersions(path:) 读取 index 的 base/ours/theirs（:1:/:2:/:3:），工作区内容直接读文件。
- 冲突文件菜单打开独立 sheet，分四个标签显示工作区、Base、我的、对方；二进制或超长内容有明确降级/截断。
- sheet 内可直接使用我的/对方/标记已解决，也可打开工作区文件；解决后刷新底层冲突列表。

### 逐次提交签名

- CommitOptions.sign 为可选三态：nil 跟随 Git 配置，true 强制 -S，false 强制 --no-gpg-sign。
- 提交面板提供“签名”菜单，显示当前模式；签名由 Git GPG/SSH 配置与 agent 执行。
- 未配置签名时强制签名会失败并保留提交草稿；不签名模式可覆盖仓库或全局的 commit.gpgsign。

### 提交签名

- 日志格式追加 %G?/%GS；CommitSummary 保留签名状态与签名者，详情页继续使用同样字段。
- 状态码映射 G/U/B/R/X/Y/E 到徽标颜色与文案；无签名不显示徽标。
- 签名验证由 Git 完成（GPG 或 SSH allowedSigners）；GitTree 只展示结果，不保存私钥或替换验证逻辑。

### Bisect

- 状态由 git rev-parse --git-path BISECT_LOG 判断，读取 git bisect log、HEAD 与当前提交说明。
- 开始前解析 good/bad 为提交哈希并检查工作区干净，避免选项注入与脏工作树切换失败。
- 标记 good/bad/skip 走统一操作门；输出解析剩余步数与首个坏提交，完成后保留 BISECT_LOG 直到用户重置。
- 对话框提供开始表单、当前候选提交、标记/跳过/重置与 bisect 日志。

### 分支与合并

- 分支行菜单支持检出、创建标签、重命名、设置/移除上游与删除；重命名与上游命令检查退出码，失败会进入 Toast/操作记录。
- 上游候选来自当前抓取到的远端分支；没有远端分支时提示先抓取。
- 合并支持普通、--no-ff 与 --squash；squash 不移动 HEAD，只把结果放入暂存区，设置互斥的 UI 状态避免同时选 no-ff 与 squash。
- 合并冲突仍进入统一冲突面板；squash 冲突按 git 的暂存/冲突状态显示。

### 分支重置

- 重置只作用于当前 HEAD，支持 soft/mixed/hard 三种模式。
- 通过仓库操作门串行化；有进行中的合并/变基时拒绝执行。
- 硬重置在设置允许时二次确认，并明确未跟踪文件不会被删除。
- 重置不会删除对象；被移动的提交仍可从 reflog 恢复（后续可补 reflog 浏览器）。

### Git LFS

- 检测 git-lfs 版本并读取 `git lfs track` 的追踪/排除模式；文件列表来自 `git lfs ls-files --size --all`。
- 初始化使用 `git lfs install --local`，追踪/取消追踪直接修改 .gitattributes，需用户提交后共享。
- fetch/pull/prune 走统一操作门与 HTTPS 凭据；prune 前二次确认。
- GitRunner 会在 PATH 中补充 /opt/homebrew/bin 与 /usr/local/bin，使从 Finder 启动的应用也能找到 git-lfs。
- 缺失 git-lfs 时 UI 给出 Homebrew 安装提示；尚未实现 LFS 锁定与多 LFS endpoint 配置。

### 提交模板与提交历史

- 打开仓库/切工作树时，若该树没有草稿，读取 commit.template 指向的文件并填入提交说明；模板只应用一次，不覆盖已有草稿。
- 模板中的注释行不计入“可提交”判断；仅剩注释时提交按钮保持禁用，与 Git 的 cleanup 行为一致。
- 提交成功后把去掉注释行的说明写入最近 20 条历史（App 级），可从提交面板时钟按钮一键复用。

### 外部工具

- Diff 外部工具调用格式为 <tool> <old-file> <new-file>；合并工具为 <tool> <base> <ours> <theirs>，支持 .app bundle 与可执行文件。
- 旧/新版本由 GitRepository.fileVersionData 按工作区、暂存区、提交或未跟踪状态生成，写入临时目录并保留扩展名。
- 冲突文件通过 git show :1:/:2:/:3: 读取 base/ours/theirs。
- 工具启动后不等待退出；合并结果仍需用户在冲突面板标记已解决并继续/中止。
- 外部工具失败会显示错误并可退回内置 Diff。

### 自动抓取

- 仓库激活或切换工作树后启动后台循环；设置变化时重建循环。
- fetchOnOpen 在激活后执行一次静默抓取，最近一分钟内已有抓取则跳过。
- 后台抓取复用仓库操作门与 HTTPS 凭据，成功后只刷新仓库元数据，失败时仅在状态栏显示警告，不打断当前页面。
- 状态栏显示上次抓取时间、抓取中状态和最近一次后台失败原因。

### HTTPS 凭据

- 账户元数据（主机、用户名、创建时间）保存在应用状态；密码或访问令牌只写入 macOS 钥匙串（kSecClassInternetPassword）。
- 网络操作前按远端 URL 解析主机与端口；取不到主机或没有匹配账户时不注入凭据。
- GitCredentialContext 是 TaskLocal；GitRunner 与 GitCloneService 发现上下文后设置 GIT_ASKPASS、GIT_ASKPASS_REQUIRE=force 和临时环境变量。
- Askpass 脚本只输出提示中包含目标主机的凭据，防止凭据被递归子模块或重定向发往其它主机。
- 密钥只在钥匙串可用时注入；SSH 仍由 ssh-agent 处理。批量多主机抓取暂不支持同时注入多个凭据。

### 托管服务 Pull Request

- HostingIntegration 解析 HTTPS / ssh:// / scp 风格远端 URL，识别 GitHub、GitLab、Bitbucket；owner 路径支持 GitLab 嵌套 group。
- 生成对比/新建 PR URL：GitHub compare、GitLab merge_requests/new、Bitbucket pull-requests/new；分支名经查询参数或路径编码。
- UI 提供远端、目标分支、来源分支与生成 URL 预览；未知托管只允许打开仓库主页。
- 仅打开浏览器页面，不调用托管 API、不接管 OAuth 或令牌；PR 是否成功由托管服务决定。

### 账户编辑与凭据测试

- 账户页支持编辑已保存账户：预填主机/用户名与 Keychain 密码，更新时先写新凭据再删除旧 host/user 组合；目标账户已存在则拒绝。
- 编辑后若旧账户是该主机默认账户，草稿中的 defaultAccounts 映射同步迁移到新 host/username。
- “测试账户”用表单中的主机/用户名/密码构造 GitCredential，经 GitCredentialContext 调用 git ls-remote；URL 主机不匹配时 askpass 不会返回密码，因此测试能验证真实凭据路径。
- 密码不写日志；编辑读取 Keychain 只为预填表单。

### 多账户 HTTPS 凭据

- CredentialAccount 支持同一 host 下多个用户名；AppSettings.defaultAccounts 记录 host → username。
- 账户页可把某个保存账户设为该主机的默认账户；删除账户时同步移除对应默认映射。
- gitCredential(forHost:) 优先默认账户，缺失时回退该主机第一个账户；凭据仍从 Keychain 读取，不进入状态/日志。
- 默认账户通过仓库设置草稿一并保存，避免即时写入覆盖其他未保存设置。

### SSH askpass

- 可选的 SSH askpass 脚本在临时目录以 0700 权限生成，只处理 passphrase/password 提示；主机密钥确认提示一律拒绝，避免自动信任未知主机。
- 通过 SSH_ASKPASS + SSH_ASKPASS_REQUIRE=force 注入 GitRunner 与 CloneService 环境；密码仅输出给 ssh，不写入磁盘、日志或状态。
- 原生对话框由 osascript 显示；取消后本次 Git 操作失败。设置页可关闭该交互，适合只用 ssh-agent 的环境。

### SSH 与跨窗口取消

- App 设置可指定 SSH 私钥；GitRunner 在每次 git 调用的环境中注入 GIT_SSH_COMMAND=ssh -i '<key>' -o IdentitiesOnly=yes；CloneService 同样注入。
- 私钥密码不保存，需用户先加入 ssh-agent；留空则使用 ~/.ssh/config。
- 操作取消通过 GitTree.cancelTask 广播；发起窗口的 cancellation token 或 cloneControl 响应，其他窗口只更新共享任务状态；1.5 秒无所有者响应时回退为标记取消。

### 收藏与分组

- 标题栏星标与仓库菜单可收藏/取消收藏当前打开仓库；isCurrentBookmarked 以 info.openPath 精确匹配。
- BookmarkGroup 与 Bookmark.groupID 持久化在 PersistedState；旧状态无这些键时解码为零组/未分组。
- 仓库浏览器按“未分组收藏 → 各组 → 最近打开”渲染；组头可重命名/删除，删除组会把收藏移回未分组。
- 收藏右键菜单提供“移动到分组”，组内计数与空组提示保留。
- 测试覆盖分组/收藏 round-trip 与旧状态兼容。

### 环境检查

- 欢迎页、帮助菜单与命令面板提供“环境检查”，异步汇总 Git 可执行文件/版本、有效提交身份（App 身份或 Git config）、默认项目目录、SSH 私钥、HTTPS 账户与当前仓库。
- 身份检查在仓库内读取 user.name/user.email，无仓库时读取 --global；缺失只警告，不阻止只读浏览。
- SSH 私钥路径展开 ~ 后检查存在性；未配置时提示使用 ssh-agent/~/.ssh/config。
- 每项可跳转到对应 Git/身份/账户设置；重新检测会重新执行检查。

### 克隆连接测试

- GitCloneService.testRemote 使用 git ls-remote --heads 验证 URL 可达并统计分支数；空仓库返回 0。
- 调用仍经过 GitCredentialContext 与 SSH askpass，因此 HTTPS/SSH 认证路径与真实克隆一致。
- 克隆对话框提供“测试连接”，成功/失败消息就地展示；测试期间禁用克隆，避免并发 Git 操作。
- 测试覆盖本地仓库分支计数、空仓库与无效 URL。

### 清理未跟踪文件

- 预览使用 git clean -nd（可选 -x），按“Would remove ”解析路径；实际清理使用 git clean -fd（可选 -x）。
- UI 显示将被删除的路径前 500 项、数量与不可撤销警告；可切换是否包含 .gitignore 忽略文件。
- 清理前 NSAlert 二次确认，执行经统一操作门并刷新状态；不会修改已跟踪内容、index、stash 或 Git 历史。
- 测试覆盖普通/忽略文件预览、清理后状态与保留 ignored 文件。

### 从备份恢复与大历史分页

- 从备份恢复：选择 bundle → 独立 git bundle verify 校验 → NSSavePanel 选择目标路径 → 复用 cloneRepository（本地 bundle 克隆）并打开仓库；目标非空直接拒绝。
- 校验不依赖已打开仓库，GitBundleService.verify 直接运行 git bundle verify。
- 日志按 250 条分页，loadMoreLog 使用 skip；1000 提交的回归测试验证两页各 250 条、顺序正确且无重叠。
- 恢复动作会显示 toast，并进入正常克隆任务/操作记录。

### 仓库 bundle 备份

- 使用 git bundle create <file> --all 导出全部 refs/提交对象；导出前删除同名旧文件以支持覆盖。
- git bundle verify 校验包完整性并在成功时提示可直接克隆；失败保留 Git stderr。
- 导出/校验都经统一操作门，任务日志可见；从 bundle 克隆可直接在克隆对话框输入 bundle 路径。
- 测试覆盖创建、verify、clone、提交顺序与标签存在。

### 键盘与无障碍

- 侧栏、顶部工具栏、日志、提交面板、详情面板使用 focusSection，Tab 顺序按区域分组。
- 提交行由 onTapGesture 改为无边框 Button，获得键盘/辅助功能激活能力，并提供提交说明、作者、日期和选择提示的 accessibilityLabel。
- 工具栏图标按钮补齐 accessibilityLabel；刷新按钮带“刷新仓库”标签。
- 标签页支持 ⇧⌘] / ⇧⌘[ 循环切换、⇧⌘W 关闭当前 diff/blame 标签；标签本身提供选择动作与选中状态。
- 快捷键对话框同步列出新增快捷键。

### 多窗口

- 主窗口由 WindowGroup 管理；⌘N 通过 AppDelegate 创建独立 NSWindow，每个窗口持有自己的 AppModel。
- 菜单命令由 CommandRouter 路由到当前 key window 的模型；窗口切换时 WindowConfigurator 的 didBecomeKey 重新绑定。
- 新窗口可携带当前 worktree 作为 pendingOpenPath；否则按持久化项目恢复。
- 只有主窗口保存窗口 frame；辅助窗口不覆盖主窗口布局。
- 草稿写入按 worktree 合并，避免两个窗口覆盖整份 drafts 字典。
- 操作记录写入 StateStore 时按任务 ID 合并；通过 GitTree.tasksChanged 通知让所有窗口刷新，清空会同步到所有窗口。
- 设置保存通过 GitTree.settingsChanged 广播；切换窗口时 CommandRouter 还会刷新 bookmarks/recent/accounts/shelves 等共享状态。
- 任务取消仍只作用于发起窗口的 cancellation token；跨窗口取消后续可接入共享操作中心。

### 键盘与无障碍

- View 菜单补齐 ⌘F 聚焦搜索、⌃⌘M 聚焦提交说明、⌥⌘S/U 暂存/取消暂存全部；聚焦前会先显示对应面板/日志，避免通知无人接收。
- 快捷键对话框与实际菜单命令保持一致，新增新建窗口、命令面板、暂存全部等条目。
- 主要图标按钮补充 accessibilityLabel（侧栏/标签关闭、详情面板、Blame、LFS、Hooks、Submodule、Rebase、Toast 等）。
- 命令面板保持完整键盘操作；后续继续补全焦点的空间顺序与 VoiceOver 朗读内容。

### 命令面板与键盘

- ⌘⇧A 打开命令面板，集中列出仓库/工作树切换与常用 Git 操作。
- 搜索按空格拆分关键词并匹配标题、说明与英文别名；↑↓ 循环选择，回车执行，Esc 关闭。
- 面板使用本地 NSEvent 监听方向键与回车，避免 TextField 抢占导航；执行前先关闭面板再派发动作。
- 关键图标按钮补充了 accessibilityLabel，命令面板本身提供完整文本标签。

### LFS 锁定

- lfsLocks 解析 git lfs locks --json；lfsLock 使用 git lfs lock <path>，解锁使用 git lfs unlock [--force] <path>。
- 远端必须支持 Git LFS locking API；错误会显示在 LFS 对话框而不阻塞其他操作。
- 锁定/解锁走统一操作门，成功后刷新 LFS 状态与锁列表；强制解锁需要确认。
- 测试使用本地 Python 模拟 LFS locking 服务，覆盖 lock/list/unlock 往返。

### Hooks 与归档

- Hook 目录由 git rev-parse --git-path hooks 解析，兼容 core.hooksPath 与工作树。
- 只管理文件存在性与可执行位，不修改 Hook 内容；支持从 .sample 复制并自动 chmod +x。
- 归档使用 git archive --format=zip|tar.gz -o <file> <commit>，从提交树生成，不包含未跟踪文件与子模块内容。

### 补丁

- 提交补丁使用 git format-patch -1 <hash> --stdout --binary；工作区补丁使用 git diff --binary HEAD。
- 导出通过 NSSavePanel 保存为 .patch；应用通过 NSOpenPanel 选择文件后以 git apply --binary 读 stdin。
- 应用只更新工作区、不创建提交；失败不会留下部分应用（git apply 默认原子）。
- 未跟踪文件不包含在工作区补丁中，需先暂存或手动处理。

### Git Flow

- 配置读自 gitflow.branch.master/develop 与 gitflow.prefix.*，未配置时根据 main/master 推断。
- 初始化创建 develop、写入本地配置并切换 develop；要求工作区干净。
- feature 从 develop 开始/完成并 no-ff 合并；release/hotfix 从 develop/master 开始，完成时合并到 master、创建 v 前缀 annotated tag、再合并回 develop 并删除分支。
- 合并冲突时保留冲突状态，交由统一冲突面板处理；未完成的分支可解决后重新执行完成操作。

### 更新检查

- UpdateService 通过 GitHub Releases API 读取稳定版（latest）或预览版（releases 列表）并做语义版本比较。
- 检查结果区分已是最新、可更新、暂无发布、失败；发行说明和安装包链接来自 Release JSON。
- 启动时若设置开启则静默检查，发现新版本只提示用户到设置页查看。
- 当前只提供下载入口，不自动替换应用；签名/公证与自动安装仍待发布设施。

### 操作重试

- performOperation 接受可选 RetryPlan；失败（抛错或 OperationResult.ok=false）时按任务 ID 保存。
- 操作记录中的“重试”只对可安全重放的操作显示，重试会创建新任务并复用原参数。
- 覆盖抓取、拉取、推送、克隆、子模块更新/同步、LFS、贮藏/Shelf 应用与自定义操作。
- RetryPlan 只在当前进程内有效；重启后历史任务仍显示但不可重试。

### 多选提交与比较

- 日志支持普通点击、Command 点击切换、Shift 点击范围选择；主选择用于详情面板。
- 多选后顶部出现操作条，可按历史顺序批量拣选，或比较恰好两个提交。
- 比较通过 `git diff <base> <target>` 获取文件列表与逐文件差异，在对话框内只读预览。
- 批量拣选按日志中的时间顺序（旧→新）传给 `git cherry-pick`，冲突复用统一冲突流程。

### 贮藏与 Shelf 浏览

- 贮藏浏览器读取 `git stash show --name-status/--numstat` 和 `git diff <stash>^ <stash>`，在对话框内完成文件列表与只读差异预览。
- Shelf 复用同一套 stash 数据结构，通过私有引用 `refs/gittree/shelves/<id>` 读取文件和差异。
- 未跟踪文件来自 stash 的第三父提交，预览时转为新增文件 Diff。
- 删除贮藏前会二次确认；应用/弹出仍复用统一的操作队列与冲突流程。

### 行级暂存

- 差异模型保留每个 hunk 中每行的 old/new 行号。
- 用户点击更改块左侧方框时，整块连续增删行被一起选中；避免只暂存替换的一半。
- `DiffPatchBuilder.linesPatch` 根据选中行重建 hunk 头、上下文和计数，只包含被选择的增删行。
- 未暂存差异用 `git apply --cached` 正向应用；暂存差异用 `-R` 反向应用，实现取消暂存所选行。
- 当前仅对修改文件（M）启用；重命名、二进制、新增/删除文件使用整文件或 hunk 操作。

### 交互式变基

- 用户从某个提交开始选择一段当前分支历史，调整顺序并标记 pick/reword/drop/squash/fixup。
- 核心层生成 Git rebase todo 文件，并通过临时 `GIT_SEQUENCE_EDITOR` 脚本把它写入 Git 的 todo 路径；`GIT_EDITOR=true` 接受默认合并说明。
- reword 不依赖 Git 的编辑器交互：todo 中先 pick，再追加 `exec git commit --amend -F <message-file>`，避免阻塞式编辑器。
- 基于父提交执行 `git rebase -i <parent>`，根提交范围使用 `--root`。
- 冲突时继续使用统一的操作状态与冲突对话框；可继续/中止/跳过。
- 当前支持 pick/reword/drop/squash/fixup、up/down 与拖拽手柄重排；拖拽使用 DropDelegate，按目标行重排并对首位 squash/fixup 重新校验。

### 文件监听

- 使用 FSEvents 监听 shared Git 目录和所有工作树，0.35s 去抖。
- 忽略对象库、node_modules、构建目录等噪声路径。
- index 变化只刷新状态；refs/HEAD/config 变化刷新引用与历史；工作区变化刷新状态并重载当前工作区 Diff/Blame。
- UI 仍有 15s 轮询作为后备。

### 写操作与任务
- 提交、合并、拉取、推送、贮藏、工作树等写操作通过 `AppModel.performOperation` 记录到操作中心。
- 操作中心保存目标工作树、开始/结束时间、错误与结果；失败不会自动重试。
- 冲突通过 `.git/MERGE_HEAD`、`.git/rebase-merge` 等文件识别；继续/中止/跳过由 `RepoOperation` 驱动。
- 非快进推送不会 force；本地提交在失败后保持不变。
- 运行中的抓取/拉取/推送/合并/变基/提交通过 TaskLocal OperationCancellation 注册 Git 进程；操作中心取消会终止实际子进程。
- 克隆由 GitCloneService 流式解析 stderr，显示阶段与百分比，并支持取消。

### Diff
- 文本 Diff 从 `git diff --no-color --no-ext-diff -M` 读取，解析为 hunk 和行。
- 并排视图按删除/新增配对；上下文行两侧各自使用旧/新行号。
- 单 hunk 暂存会把 hunk 序列化为标准补丁，通过 `git apply --cached` 写入 index；取消暂存使用 `-R`。
- 图片差异读取工作区/index/提交对象中的二进制内容，转为 `NSImage` 比较。

### 持久化
- 状态保存在 `~/Library/Application Support/GitTree/state.json`。
- 只保存 UI 状态、收藏、最近项目、草稿、窗口尺寸和操作记录；不保存密码或令牌。
- 仓库设置写入本地 Git 配置；全局写入受 `writeGlobalGitConfig` 开关限制。

## 独立提交搜索视图

- MainViewKind 新增 search；侧栏搜索、顶部放大镜与 Cmd-F 统一打开提交搜索页，而不是只聚焦 Log 过滤框。
- 搜索页支持提交说明/哈希、作者、路径组合过滤，结果来自统一 git log 查询；点击结果更新提交详情。
- 搜索页与 Log 共用模型过滤条件，清除过滤会回到引导态。
- 侧栏字体统一使用系统默认字体，去掉 monospaced；正文统一 primary、分组标题 secondary、计数 tertiary，仅当前分支蓝点使用 accent。

## 中央文件状态视图

- MainViewKind 新增 workingCopy；文件状态入口/Tab 将中央区域切换为独立的状态页，而不是只聚焦提交面板。
- 状态页按冲突/已暂存/未暂存/未跟踪分组，展示路径、状态码与增删行；点击行打开对应工作区/暂存区 Diff，右键可暂存/取消暂存或放弃工作区更改。
- 历史/搜索仍进入 Log；搜索通过 focusSearchToken 驱动，避免通知在 LogView 尚未挂载时丢失。
- 侧栏入口、Log Tab、文件状态 Tab 保持选中态一致。

## 侧栏工作树资源树

- 主工作区和每个外置工作树各自拥有文件状态/历史/搜索入口与“仓库资源”折叠区；资源区包含分支（按目录分组）、标签、远端及其远端分支、更多仓库管理入口。
- 分支/标签/远端列表内联展示，不再为查看列表强制打开弹窗；创建分支/标签、远端管理仍复用现有编辑对话框。切换、创建、抓取等动作会先激活对应工作树，避免在错误工作树执行。
- 资源数据由同一仓库共享，但 UI 按工作树归属呈现；只自动展开当前活动工作树的资源区，切换时自动收起其它树，保持侧栏紧凑。
- 工作树切换不再显示全屏加载遮罩，也不重新读取共享 branches/tags/remotes；只读取当前工作树 status 与第一页历史，并先展示缓存状态。
- 文件状态/历史/搜索统一走 activateWorkspace(path:section:)，先完成切换再执行视图/焦点动作，并驱动入口选中态。

## 性能
- 历史一次加载 250 条，滚动到底部再分页。
- 提交图按已加载窗口计算泳道，最多显示 12 条并发 lane。
- 自动刷新只轮询当前工作树状态；切回窗口时刷新一次。
- 设置默认关闭后台抓取，避免意外网络访问。

## 安全
- 不读取或写入项目中的 `AGENTS.md`/脚本；自定义操作必须由用户显式配置。
- 打开外部链接只允许 http/https/mailto。
- Git 进程使用 `GIT_TERMINAL_PROMPT=0`，认证交给系统凭据助手/SSH Agent。
- 与 SourceTree 一样，GitTree 不能替代远端服务器的权限与服务端保护规则。