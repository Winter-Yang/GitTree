import SwiftUI

struct TitleBarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 9) {
                LogoMark(size: 22)
                Text("GitTree")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Menu {
                    ForEach(model.repos) { repo in
                        Button {
                            Task { await model.selectRepo(id: repo.id) }
                        } label: {
                            Label(repo.name, systemImage: repo.id == model.activeRepoID ? "checkmark" : "folder")
                        }
                    }
                    if !model.repos.isEmpty { Divider() }
                    Button("打开仓库…") { openPanel() }
                    Button("仓库浏览器…") { model.openDialog(.browser) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "folder")
                            .font(.system(size: 11.5, weight: .medium))
                        Text(model.info?.name ?? "打开仓库")
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color.appSecondary)
                    }
                    .foregroundStyle(Color.appText)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.appHover.opacity(0.7), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }
            .padding(.leading, 86)

            Spacer(minLength: 14)

            if let info = model.info {
                HStack(spacing: 10) {
                    Menu {
                        ForEach(info.worktrees) { wt in
                            Button {
                                Task { await model.switchWorktree(wt.path) }
                            } label: {
                                Label("\(wt.displayName)\(wt.branch.map { " · \($0)" } ?? "")", systemImage: wt.path == model.worktree ? "checkmark" : "arrow.triangle.branch")
                            }
                        }
                        Divider()
                        Button("管理工作树…") { model.openDialog(.worktrees) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.appSecondary)
                            Text(currentWorktreeLabel)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Color.appText)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundStyle(Color.appTertiary)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.appHover.opacity(0.55), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()

                    if let branch = model.info?.branch ?? model.status?.branch {
                        HStack(spacing: 5) {
                            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                                .font(.system(size: 10.5))
                            Text(branch)
                                .font(AppFont.monoSmall)
                        }
                        .foregroundStyle(Color.appSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.appPanel.opacity(0.8), in: Capsule())
                        .overlay(Capsule().stroke(Color.appBorder, lineWidth: 0.7))
                    } else if model.info?.detached == true {
                        Text("detached HEAD")
                            .font(AppFont.monoSmall)
                            .foregroundStyle(Color.appOrange)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Color.appOrange.opacity(0.1), in: Capsule())
                    }
                }
            }

            Spacer(minLength: 14)

            HStack(spacing: 12) {
                if let worktree = model.worktree {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 10))
                        Text("当前工作区：\(currentWorktreeLabel)")
                            .font(.system(size: 11.5))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.appSecondary)
                    .help(worktree)
                }
                if model.info != nil {
                    Button { model.toggleBookmark() } label: {
                        Image(systemName: model.isCurrentBookmarked ? "star.fill" : "star")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(model.isCurrentBookmarked ? Color.appOrange : Color.appSecondary)
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(model.isCurrentBookmarked ? "取消收藏当前仓库" : "收藏当前仓库")
                    .accessibilityLabel(model.isCurrentBookmarked ? "取消收藏当前仓库" : "收藏当前仓库")
                }
                Button {
                    model.showLog()
                    NotificationCenter.default.post(name: .gitTreeFocusSearch, object: nil)
                } label: {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("搜索提交")
            }
            .padding(.trailing, 16)
        }
        .frame(height: AppMetrics.titlebarHeight)
        .background(
            ZStack {
                Color.appTitlebar
                WindowDragView()
            }
        )
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
        }
        .focusSection()
    }

    private var currentWorktreeLabel: String {
        guard let info = model.info else { return "" }
        if let wt = info.worktrees.first(where: { $0.path == model.worktree }) {
            return wt.displayName
        }
        return info.name
    }

    private func openPanel() {
        if let path = model.selectDirectory(title: "打开 Git 仓库") {
            Task { _ = await model.openRepository(path: path) }
        }
    }
}

struct ToolbarView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showMergeMenu = false

    var body: some View {
        HStack(spacing: 4) {
            ToolbarButton(title: "提交", icon: "arrow.up.circle", shortcut: "⌘↩") {
                NotificationCenter.default.post(name: .gitTreeCommit, object: nil)
            }
            .disabled(model.info == nil)
            ToolbarButton(title: "拉取", icon: "arrow.down.circle", shortcut: "⇧⌘L") {
                model.openDialog(.pull)
            }
            .disabled(model.info == nil)
            ToolbarButton(title: "推送", icon: "arrow.up.to.line", shortcut: "⇧⌘P") {
                model.openDialog(.push(commitCreated: false))
            }
            .disabled(model.info == nil)
            ToolbarButton(title: "抓取", icon: "arrow.clockwise", shortcut: "⇧⌘F") {
                model.openDialog(.fetch)
            }
            .disabled(model.info == nil)

            ToolbarDivider()

            Menu {
                Button("新建分支…") { model.openDialog(.createBranch(startPoint: "HEAD")) }
                Button("本地分支…") { model.openDialog(.branches) }
                Button("合并…") { model.openDialog(.merge) }
                Divider()
                Button("标签…") { model.openDialog(.tags) }
                Button("远程仓库…") { model.openDialog(.remotes) }
                Button("贮藏…") { model.openDialog(.stash) }
                Button("已贮藏…") { model.openDialog(.stashes) }
                Divider()
                Button("管理工作树…") { model.openDialog(.worktrees) }
                Divider()
                Button("应用补丁…") { Task { await model.applyPatchFromFile() } }
                Button("导出工作区补丁…") { Task { await model.exportWorkingTreePatch() } }
                Button("操作记录…") { model.openDialog(.operations) }
            } label: {
                ToolbarLabel(title: "分支", icon: "arrow.triangle.branch", chevron: true)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(model.info == nil)

            MoreMenu()
                .disabled(model.info == nil)

            Spacer()

            ToolbarIcon(title: "在 Finder 中显示", icon: "folder") {
                model.revealInFinder()
            }
            .disabled(model.info == nil)
            ToolbarIcon(title: "终端", icon: "terminal") {
                model.openTerminal()
            }
            .disabled(model.info == nil)
            ToolbarDivider()
            ToolbarButton(title: "仓库设置", icon: "slider.horizontal.3") {
                model.openDialog(.repoSettings(.remotes))
            }
            .disabled(model.info == nil)
            ToolbarButton(title: "App 设置", icon: "gearshape") {
                model.openDialog(.appSettings(.general))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: AppMetrics.toolbarHeight)
        .background(Color.appToolbar)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
        }
        .focusSection()
    }
}

private struct MoreMenu: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Menu {
            Button("合并…") { model.openDialog(.merge) }
            Button("贮藏…") { model.openDialog(.stash) }
            Button("标签…") { model.openDialog(.tags) }
            Button("远程仓库…") { model.openDialog(.remotes) }
            Button("本地分支…") { model.openDialog(.branches) }
            Divider()
            Button("刷新") { Task { await model.refreshAll() } }
            Button("操作记录…") { model.openDialog(.operations) }
            if !model.settings.customActions.isEmpty {
                Divider()
                Menu("自定义操作") {
                    ForEach(model.settings.customActions) { action in
                        Button(action.name) {
                            Task { await model.runCustomAction(action) }
                        }
                    }
                }
            }
            Divider()
            Button("键盘快捷键…") { model.openDialog(.shortcuts) }
            Button("关于 GitTree") { model.openDialog(.about) }
        } label: {
            ToolbarLabel(title: "更多", icon: "ellipsis", chevron: true)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}

struct ToolbarButton: View {
    var title: String
    var icon: String
    var shortcut: String? = nil
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ToolbarLabel(title: title, icon: icon, chevron: false)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(hovering ? Color.appHover : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(shortcut.map { "\(title)  \($0)" } ?? title)
        .accessibilityLabel(title)
    }
}

struct ToolbarLabel: View {
    var title: String
    var icon: String
    var chevron: Bool

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.appSecondary)
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.appText)
            if chevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(Color.appTertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

struct ToolbarIcon: View {
    var title: String
    var icon: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.appSecondary)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.appHover : Color.clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(title)
        .accessibilityLabel(title)
    }
}

struct ToolbarDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.appBorder)
            .frame(width: 0.7, height: 18)
            .padding(.horizontal, 3)
    }
}