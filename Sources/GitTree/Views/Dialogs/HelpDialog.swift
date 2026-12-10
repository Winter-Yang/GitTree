import SwiftUI
import GitTreeCore

enum HelpDestination {
    case environmentCheck
    case browser
    case clone
    case accounts
    case gitSettings
    case fileSearch
    case pullRequest
    case noteSync
    case reflog
    case stashes
    case clean
    case worktrees
    case submodules
    case lfs
    case bisect
    case gitFlow
    case shortcuts

    var title: String {
        switch self {
        case .environmentCheck: return "环境检查"
        case .browser: return "仓库浏览器"
        case .clone: return "克隆"
        case .accounts: return "账户设置"
        case .gitSettings: return "Git 设置"
        case .fileSearch: return "文件搜索"
        case .pullRequest: return "Pull Request"
        case .noteSync: return "同步备注"
        case .reflog: return "Reflog"
        case .stashes: return "已贮藏"
        case .clean: return "清理未跟踪"
        case .worktrees: return "工作树"
        case .submodules: return "子模块"
        case .lfs: return "Git LFS"
        case .bisect: return "Bisect"
        case .gitFlow: return "Git Flow"
        case .shortcuts: return "快捷键"
        }
    }
}

struct HelpTopic: Identifiable {
    var id: String
    var category: String
    var title: String
    var detail: String
    var destination: HelpDestination?
    var keywords: String = ""
}

struct HelpDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""

    private let topics: [HelpTopic] = [
        HelpTopic(id: "start", category: "快速开始", title: "打开、克隆或初始化仓库", detail: "⌘O 打开现有仓库，⇧⌘O 克隆，⇧⌘N 在空目录初始化；欢迎页和仓库浏览器会记录最近项目。", destination: .browser, keywords: "open clone init 打开 克隆 初始化"),
        HelpTopic(id: "health", category: "快速开始", title: "检查环境", detail: "确认 Git、提交身份、默认目录、SSH 私钥与 HTTPS 账户；缺失项可以直接跳到对应设置。", destination: .environmentCheck, keywords: "setup health 环境 检查 身份 ssh"),
        HelpTopic(id: "bookmarks", category: "快速开始", title: "收藏与分组", detail: "标题栏星标收藏当前仓库；仓库浏览器支持自定义分组，右键收藏可移动到分组。", destination: .browser, keywords: "bookmark favorite group 收藏 分组"),
        HelpTopic(id: "commit", category: "提交与历史", title: "暂存、提交与推送", detail: "在提交面板按文件/行块暂存，⌘↩ 提交，⇧⌘↩ 提交并推送。推送被拒绝时本地提交不会丢失。", keywords: "stage commit push 暂存 提交 推送"),
        HelpTopic(id: "history", category: "提交与历史", title: "文件历史与重命名", detail: "文件右键查看历史，git log --follow 会跟随重命名；日志头部可清除过滤回到全量历史。", keywords: "history follow rename 历史 重命名"),
        HelpTopic(id: "search", category: "提交与历史", title: "搜索提交与文件内容", detail: "⌘F 聚焦提交搜索；⌥⌘F 搜索已跟踪文件内容，结果可打开带行高亮的文件查看器。", destination: .fileSearch, keywords: "search grep 搜索 文件"),
        HelpTopic(id: "notes", category: "提交与历史", title: "提交备注", detail: "详情面板可添加/编辑 Git notes；备注不会随普通 push 同步，需要使用“同步注释”。", destination: .noteSync, keywords: "notes 备注"),
        HelpTopic(id: "accounts", category: "同步与认证", title: "HTTPS 多账户", detail: "同一主机可保存多个账户并指定默认；账户可编辑、用仓库 URL 测试凭据。", destination: .accounts, keywords: "account https token 账户 凭据"),
        HelpTopic(id: "ssh", category: "同步与认证", title: "SSH 私钥与密码提示", detail: "可指定私钥路径；需要密码时通过原生对话框询问，不落盘。未知主机密钥不会被自动接受。", destination: .gitSettings, keywords: "ssh key passphrase 私钥 密码"),
        HelpTopic(id: "clone-test", category: "同步与认证", title: "克隆前测试连接", detail: "克隆对话框的“测试连接”会用真实凭据执行 git ls-remote，显示远端分支数或认证错误。", destination: .clone, keywords: "clone test remote 克隆 测试"),
        HelpTopic(id: "pr", category: "同步与认证", title: "创建 Pull Request", detail: "GitHub / GitLab / Bitbucket 远端可生成对比页面并在浏览器创建 PR；不会接管 OAuth。", destination: .pullRequest, keywords: "pull request pr 托管 merge"),
        HelpTopic(id: "conflict", category: "冲突与恢复", title: "冲突逐块解决", detail: "冲突文件菜单可并排查看双方与 Base，按块选择我的/对方/两者/Base，应用后自动 git add。", keywords: "conflict merge 冲突 解决"),
        HelpTopic(id: "reflog", category: "冲突与恢复", title: "Reflog 与误操作恢复", detail: "Reflog 显示 HEAD 移动历史，可查看并重置到旧状态；重置前会显示影响范围。", destination: .reflog, keywords: "reflog reset 恢复 重置"),
        HelpTopic(id: "stash", category: "冲突与恢复", title: "贮藏与 Shelf", detail: "Stash 与 IDE Shelf 分开管理；支持 keep-index、apply-index、从贮藏建分支、冲突时保留原记录。", destination: .stashes, keywords: "stash shelf 贮藏"),
        HelpTopic(id: "clean", category: "冲突与恢复", title: "清理未跟踪文件", detail: "预览 git clean 结果，可选包含 .gitignore 忽略文件，二次确认后不可撤销地删除。", destination: .clean, keywords: "clean 清理 未跟踪"),
        HelpTopic(id: "bundle", category: "冲突与恢复", title: "完整仓库备份", detail: "仓库菜单可用 git bundle 导出所有分支/标签/历史并校验；也可以从 bundle 恢复为新仓库。", keywords: "bundle backup restore 备份 恢复"),
        HelpTopic(id: "worktree", category: "高级功能", title: "工作树", detail: "同一仓库可登记多个检出目录；侧栏自动发现并显示，支持切换、添加、移除与清理失效记录。", destination: .worktrees, keywords: "worktree 工作树"),
        HelpTopic(id: "submodule", category: "高级功能", title: "子模块", detail: "支持添加、更新、同步 URL 与移除；子模块状态会显示未初始化/修改/冲突。", destination: .submodules, keywords: "submodule 子模块"),
        HelpTopic(id: "lfs", category: "高级功能", title: "Git LFS", detail: "查看 LFS 文件、追踪模式、锁定与拉取；锁定操作需要远端 LFS 服务支持。", destination: .lfs, keywords: "lfs large file 大文件 锁定"),
        HelpTopic(id: "bisect", category: "高级功能", title: "Bisect", detail: "选择好/坏提交后逐步标记，定位引入问题的提交；支持重置与查看剩余步骤。", destination: .bisect, keywords: "bisect 二分 定位"),
        HelpTopic(id: "flow", category: "高级功能", title: "Git Flow", detail: "支持初始化、feature/release/hotfix 的创建与完成；完成时按配置合并并删除分支。", destination: .gitFlow, keywords: "git flow 分支模型"),
        HelpTopic(id: "shortcuts", category: "高级功能", title: "键盘快捷键", detail: "查看完整快捷键，包括命令面板、提交、抓取/拉取/推送、切换面板与标签页。", destination: .shortcuts, keywords: "shortcut keyboard 快捷键")
    ]

    private var filtered: [HelpTopic] {
        guard !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return topics }
        let query = search.lowercased()
        return topics.filter {
            $0.title.lowercased().contains(query) ||
            $0.detail.lowercased().contains(query) ||
            $0.keywords.lowercased().contains(query) ||
            $0.category.lowercased().contains(query)
        }
    }

    private var categories: [String] {
        var result: [String] = []
        for topic in filtered where !result.contains(topic.category) {
            result.append(topic.category)
        }
        return result
    }

    var body: some View {
        DialogWindow(title: "GitTree 帮助", subtitle: "常用工作流、功能入口与排错提示", width: 820, height: 640) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                    TextField("搜索帮助主题", text: $search)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11.5))
                    if !search.isEmpty {
                        Button { search = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.appTertiary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("清除帮助搜索")
                    }
                }
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.8))
                .padding(14)
                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "questionmark.circle")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(Color.appTertiary)
                        Text("没有匹配的帮助主题")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.appSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(categories, id: \.self) { category in
                                Text(category)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(Color.appSecondary)
                                    .padding(.horizontal, 16)
                                    .padding(.top, 14)
                                    .padding(.bottom, 5)
                                ForEach(filtered.filter { $0.category == category }) { topic in
                                    topicRow(topic)
                                }
                            }
                        }
                        .padding(.bottom, 10)
                    }
                }
            }
        } footer: {
            Button("键盘快捷键") { model.openDialog(.shortcuts) }
                .buttonStyle(.bordered)
                .controlSize(.small)
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
        .focusSection()
    }

    private func topicRow(_ topic: HelpTopic) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 11))
                .foregroundStyle(Color.appAccent)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(topic.title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Text(topic.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let destination = topic.destination {
                Button(destination.title) { open(destination) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appAccent)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder.opacity(0.35)).frame(height: 0.5).padding(.leading, 44)
        }
    }

    private func open(_ destination: HelpDestination) {
        switch destination {
        case .environmentCheck: model.openDialog(.environmentCheck)
        case .browser: model.openDialog(.browser)
        case .clone: model.openDialog(.clone)
        case .accounts: model.openDialog(.appSettings(.accounts))
        case .gitSettings: model.openDialog(.appSettings(.git))
        case .fileSearch: model.openDialog(.fileSearch)
        case .pullRequest: model.openDialog(.pullRequest)
        case .noteSync: model.openDialog(.noteSync)
        case .reflog: model.openDialog(.reflog)
        case .stashes: model.openDialog(.stashes)
        case .clean: model.openDialog(.clean)
        case .worktrees: model.openDialog(.worktrees)
        case .submodules: model.openDialog(.submodules)
        case .lfs: model.openDialog(.lfs)
        case .bisect: model.openDialog(.bisect)
        case .gitFlow: model.openDialog(.gitFlow)
        case .shortcuts: model.openDialog(.shortcuts)
        }
    }
}
