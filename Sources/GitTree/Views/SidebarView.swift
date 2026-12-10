import SwiftUI
import GitTreeCore

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel
    @State private var hoveredWorktree: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 11, weight: .medium))
                    Text("项目").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(Color.appText)
                Spacer()
                Text("Project")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    SectionLabel(title: "主工作区", english: "WORKSPACE")
                        .padding(.top, 10)

                    if let info = model.info {
                        MainWorkspaceCard(info: info)
                    }

                    SectionLabel(title: "工作树", english: "WORKTREES", count: externalWorktrees.count)
                        .padding(.top, 14)

                    if externalWorktrees.isEmpty {
                        Text("暂无外置工作树")
                            .font(AppFont.small)
                            .foregroundStyle(Color.appTertiary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 5)
                    } else {
                        ForEach(externalWorktrees) { worktree in
                            WorktreeCard(worktree: worktree, status: model.status(for: worktree))
                                .padding(.horizontal, 8)
                        }
                    }

                    Button {
                        model.openDialog(.worktrees)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .semibold))
                            Text("管理工作树…")
                                .font(.system(size: 11.5))
                        }
                        .foregroundStyle(Color.appSecondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Rectangle()
                        .fill(Color.appBorder)
                        .frame(height: 0.7)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)

                    SectionLabel(title: "仓库", english: "REPOSITORY")

                    RepoNavRow(icon: "arrow.triangle.branch", title: "分支", count: model.branches.filter { !$0.isRemote }.count) {
                        model.openDialog(.branches)
                    }
                    RepoNavRow(icon: "tag", title: "标签", count: model.tags.count) {
                        model.openDialog(.tags)
                    }
                    RepoNavRow(icon: "network", title: "远端", count: model.remotes.count) {
                        model.openDialog(.remotes)
                    }
                    RepoNavRow(icon: "shippingbox", title: "子模块", count: model.submodules.count) {
                        model.openDialog(.submodules)
                    }
                    RepoNavRow(icon: "arrow.left.and.right", title: "Bisect", count: 0) {
                        model.openDialog(.bisect)
                    }
                    RepoNavRow(icon: "arrow.triangle.branch", title: "Git Flow", count: model.gitFlowStatus?.branches.count ?? 0) {
                        model.openDialog(.gitFlow)
                    }
                    RepoNavRow(icon: "arrow.up.arrow.down.square", title: "Git LFS", count: model.lfsStatus?.files.count ?? 0) {
                        model.openDialog(.lfs)
                    }
                    RepoNavRow(icon: "archivebox", title: "已贮藏", count: model.stashes.count) {
                        model.openDialog(.stashes)
                    }
                    RepoNavRow(icon: "list.bullet.rectangle", title: "操作记录", count: model.tasks.filter { $0.state == .running }.count) {
                        model.openDialog(.operations)
                    }

                    Spacer(minLength: 18)
                }
                .padding(.bottom, 14)
            }

            HStack(spacing: 8) {
                Button {
                    model.openDialog(.addWorktree)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                        Text("添加工作树")
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(Color.appSecondary)
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    Task { await model.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appSecondary)
                }
                .buttonStyle(.plain)
                .help("刷新")
                .accessibilityLabel("刷新仓库")
            }
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Color.appSubtle)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
            }
        }
        .background(Color.appSidebar)
    }

    private var externalWorktrees: [WorktreeInfo] {
        guard let info = model.info else { return [] }
        return info.worktrees.filter { !$0.isMain }
    }
}

struct SectionLabel: View {
    var title: String
    var english: String
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.appSecondary)
            Text(english)
                .font(.system(size: 9, weight: .medium))
                .kerning(0.5)
                .foregroundStyle(Color.appTertiary)
            if let count {
                Text("\(count)")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(Color.appTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
    }
}

struct MainWorkspaceCard: View {
    @EnvironmentObject private var model: AppModel
    let info: RepoInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Color.appAccent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.name)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.appText)
                        .lineLimit(1)
                    Text(info.branch ?? (info.detached ? "detached HEAD" : "空仓库"))
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)

            VStack(spacing: 1) {
                NavActionRow(icon: "doc.text", title: "文件状态", count: model.allFilesCount, shortcut: nil) {
                    model.commitPanelVisible = true
                    NotificationCenter.default.post(name: .gitTreeFocusCommit, object: nil)
                }
                NavActionRow(icon: "clock", title: "历史", count: nil, shortcut: nil) {
                    model.showLog()
                }
                NavActionRow(icon: "magnifyingglass", title: "搜索", count: nil, shortcut: nil) {
                    model.showLog()
                    NotificationCenter.default.post(name: .gitTreeFocusSearch, object: nil)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .background(Color.appPanel.opacity(0.55), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Color.appBorder.opacity(0.8), lineWidth: 0.7))
        .padding(.horizontal, 8)
    }
}

struct WorktreeCard: View {
    @EnvironmentObject private var model: AppModel
    let worktree: WorktreeInfo
    let status: RepoStatus?
    @State private var hovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 7) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 12))
                    .foregroundStyle(isActive ? Color.appAccent : Color.appSecondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(worktree.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color.appText)
                        .lineLimit(1)
                    if let branch = worktree.branch {
                        Text(branch)
                            .font(AppFont.monoSmall)
                            .foregroundStyle(Color.appTertiary)
                            .lineLimit(1)
                    }
                    if worktree.locked || worktree.prunable {
                        Text(worktree.prunable ? "路径不可用" : "已锁定")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appOrange)
                    }
                }
                Spacer()
                if let status, status.stagedCount + status.unstagedCount + status.untrackedCount > 0 {
                    Text("\(status.stagedCount + status.unstagedCount + status.untrackedCount)")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.appSecondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.appBorder.opacity(0.7), in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 7)

            VStack(spacing: 1) {
                NavActionRow(icon: "doc.text", title: "文件状态", count: status.map { $0.stagedCount + $0.unstagedCount + $0.untrackedCount } ?? 0, compact: true) {
                    Task { await model.switchWorktree(worktree.path) }
                    model.commitPanelVisible = true
                }
                NavActionRow(icon: "clock", title: "历史", count: nil, compact: true) {
                    Task { await model.switchWorktree(worktree.path) }
                    model.showLog()
                }
                NavActionRow(icon: "magnifyingglass", title: "搜索", count: nil, compact: true) {
                    Task { await model.switchWorktree(worktree.path) }
                    model.showLog()
                    NotificationCenter.default.post(name: .gitTreeFocusSearch, object: nil)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 5)
            .opacity(isActive || hovered ? 1 : 0.82)
        }
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isActive ? Color.appAccentSoft : (hovered ? Color.appHover.opacity(0.7) : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(isActive ? Color.appAccent.opacity(0.45) : Color.appBorder.opacity(hovered ? 0.9 : 0.45), lineWidth: 0.7)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            Task { await model.switchWorktree(worktree.path) }
        }
        .onHover { hovered = $0 }
        .contextMenu {
            Button("定位到此工作树") { Task { await model.switchWorktree(worktree.path) } }
            Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: worktree.path)]) }
            Button("复制路径") { model.copyToPasteboard(worktree.path) }
            Divider()
            Button("管理工作树…") { model.openDialog(.worktrees) }
        }
        .help(worktree.path)
    }

    private var isActive: Bool {
        model.worktree == worktree.path
    }
}

struct NavActionRow: View {
    var icon: String
    var title: String
    var count: Int?
    var compact = false
    var shortcut: String?
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: compact ? 10.5 : 11.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: compact ? 11.5 : 12))
                    .foregroundStyle(Color.appText)
                Spacer()
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.appBorder.opacity(0.55), in: Capsule())
                }
                if let shortcut {
                    Text(shortcut).font(AppFont.tiny).foregroundStyle(Color.appTertiary)
                }
            }
            .padding(.horizontal, compact ? 8 : 7)
            .padding(.vertical, compact ? 3.5 : 4.5)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 4.5).fill(hovering ? Color.appHover : Color.clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct RepoNavRow: View {
    var icon: String
    var title: String
    var count: Int
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 16)
                Text(title)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.appText)
                Spacer()
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .background(RoundedRectangle(cornerRadius: 4.5).fill(hovering ? Color.appHover : Color.clear).padding(.horizontal, 6))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}