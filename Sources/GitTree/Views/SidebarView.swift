import SwiftUI
import AppKit
import GitTreeCore

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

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
                    .font(.system(size: 9.5, weight: .medium))
                    .kerning(0.4)
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.horizontal, 14)
            .frame(height: 40)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if let info = model.info {
                        SectionLabel(title: "主工作区", english: "WORKSPACE")
                            .padding(.top, 8)
                        MainWorkspaceCard(info: info)

                        SectionLabel(title: "工作树", english: "WORKTREES", count: externalWorktrees.count)
                            .padding(.top, 10)
                        if externalWorktrees.isEmpty {
                            Text("暂无外置工作树")
                                .font(.system(size: 10.5))
                                .foregroundStyle(Color.appTertiary)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 4)
                        } else {
                            ForEach(externalWorktrees) { worktree in
                                WorktreeCard(worktree: worktree)
                                    .padding(.horizontal, 8)
                            }
                        }
                        Button {
                            model.openDialog(.worktrees)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "plus")
                                    .font(.system(size: 9, weight: .semibold))
                                Text("管理工作树…")
                                    .font(.system(size: 10.5))
                            }
                            .foregroundStyle(Color.appSecondary)
                            .padding(.leading, 18)
                            .padding(.vertical, 6)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        VStack(spacing: 8) {
                            Image(systemName: "shippingbox")
                                .font(.system(size: 24, weight: .light))
                                .foregroundStyle(Color.appTertiary)
                            Text("没有打开仓库")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.appSecondary)
                            Button("打开仓库…") {
                                if let path = model.selectDirectory(title: "打开 Git 仓库") {
                                    Task { _ = await model.openRepository(path: path) }
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                    }
                    Spacer(minLength: 16)
                }
                .padding(.bottom, 12)
            }

            HStack(spacing: 8) {
                Button {
                    model.openDialog(.addWorktree)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                        Text("添加工作树")
                            .font(.system(size: 11))
                    }
                    .foregroundStyle(Color.appSecondary)
                }
                .buttonStyle(.plain)
                Spacer()
                Button {
                    Task { await model.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.appSecondary)
                }
                .buttonStyle(.plain)
                .help("刷新")
                .accessibilityLabel("刷新仓库")
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Color.appSubtle)
            .overlay(alignment: .top) {
                Rectangle().fill(Color.appBorder).frame(height: 0.7)
            }
        }
        .background(Color.appSidebar)
        .focusSection()
    }

    private var externalWorktrees: [WorktreeInfo] {
        guard let info = model.info else { return [] }
        return info.worktrees.filter { !$0.isMain }
    }
}

struct SidebarSectionLabel: View {
    var title: String
    var english: String
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.appSecondary)
            Text(english)
                .font(.system(size: 8.5, weight: .medium))
                .kerning(0.4)
                .foregroundStyle(Color.appTertiary)
            if let count {
                Text("\(count)")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.appTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 3)
    }
}

struct MainWorkspaceCard: View {
    @EnvironmentObject private var model: AppModel
    let info: RepoInfo

    private var path: String { info.openPath }
    private var active: Bool { model.worktree == path }
    private var status: RepoStatus? { active ? model.status : model.statuses[path] }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            header
            navigationRows
            WorkspaceResourcesView(worktreePath: path, isActive: active)
        }
        .padding(.vertical, 3)
        .background(active ? Color.appAccentSoft.opacity(0.55) : Color.clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(alignment: .leading) {
            if active {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.appAccent)
                    .frame(width: 2)
                    .padding(.vertical, 5)
            }
        }
        .padding(.horizontal, 8)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "shippingbox")
                .font(.system(size: 11.5))
                .foregroundStyle(active ? Color.appAccent : Color.appSecondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.name)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                Text(info.branch ?? (info.detached ? "detached HEAD" : "空仓库"))
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(Color.appTertiary)
                    .lineLimit(1)
            }
            Spacer()
            headerStatus
        }
        .padding(.horizontal, 9)
        .padding(.top, 5)
        .padding(.bottom, 3)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !active else { return }
            Task { await model.activateWorkspace(path: path) }
        }
        .contextMenu {
            Button("切换到此工作区") { Task { await model.activateWorkspace(path: path) } }
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
            Button("复制路径") { model.copyToPasteboard(path) }
            Divider()
            Button("管理工作树…") { model.openDialog(.worktrees) }
        }
        .help(path)
    }

    @ViewBuilder
    private var headerStatus: some View {
        if model.switchingWorktreePath == path {
            ProgressView().controlSize(.mini).scaleEffect(0.65)
        } else if let status, status.stagedCount + status.unstagedCount + status.untrackedCount > 0 {
            Text("\(status.stagedCount + status.unstagedCount + status.untrackedCount)")
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(Color.appSecondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Color.appBorder.opacity(0.55), in: Capsule())
        }
    }

    private var navigationRows: some View {
        VStack(spacing: 0) {
            WorkspaceNavigationRow(
                icon: "doc.text",
                title: "文件状态",
                count: status.map { $0.stagedCount + $0.unstagedCount + $0.untrackedCount } ?? 0,
                selected: active && model.workspaceSection == .changes
            ) {
                Task { await model.activateWorkspace(path: path, section: .changes) }
            }
            WorkspaceNavigationRow(
                icon: "clock",
                title: "历史",
                count: nil,
                selected: active && model.workspaceSection == .history
            ) {
                Task { await model.activateWorkspace(path: path, section: .history) }
            }
            WorkspaceNavigationRow(
                icon: "magnifyingglass",
                title: "搜索",
                count: nil,
                selected: active && model.workspaceSection == .search
            ) {
                Task { await model.activateWorkspace(path: path, section: .search) }
            }
        }
        .padding(.horizontal, 4)
    }
}

struct WorktreeCard: View {
    @EnvironmentObject private var model: AppModel
    let worktree: WorktreeInfo
    @State private var hovered = false

    private var active: Bool { model.worktree == worktree.path }
    private var status: RepoStatus? { model.status(for: worktree) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            header
            navigationRows
            WorkspaceResourcesView(worktreePath: worktree.path, isActive: active)
        }
        .padding(.vertical, 3)
        .background(
            active
                ? Color.appAccentSoft.opacity(0.55)
                : (hovered ? Color.appHover.opacity(0.4) : Color.clear),
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .overlay(alignment: .leading) {
            if active {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.appAccent)
                    .frame(width: 2)
                    .padding(.vertical, 5)
            }
        }
        .onHover { hovered = $0 }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 11))
                .foregroundStyle(active ? Color.appAccent : Color.appSecondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(worktree.displayName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                if let branch = worktree.branch {
                    Text(branch)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(Color.appTertiary)
                        .lineLimit(1)
                }
                if worktree.locked || worktree.prunable {
                    Text(worktree.prunable ? "路径不可用" : "已锁定")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.appOrange)
                }
            }
            Spacer()
            if model.switchingWorktreePath == worktree.path {
                ProgressView().controlSize(.mini).scaleEffect(0.65)
            } else if let status, status.stagedCount + status.unstagedCount + status.untrackedCount > 0 {
                Text("\(status.stagedCount + status.unstagedCount + status.untrackedCount)")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(Color.appSecondary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.appBorder.opacity(0.55), in: Capsule())
            }
        }
        .padding(.horizontal, 9)
        .padding(.top, 5)
        .padding(.bottom, 3)
        .contentShape(Rectangle())
        .onTapGesture {
            guard !active else { return }
            Task { await model.activateWorkspace(path: worktree.path) }
        }
        .contextMenu {
            Button("定位到此工作树") { Task { await model.activateWorkspace(path: worktree.path) } }
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: worktree.path)])
            }
            Button("复制路径") { model.copyToPasteboard(worktree.path) }
            Divider()
            Button("管理工作树…") { model.openDialog(.worktrees) }
        }
        .help(worktree.path)
    }

    private var navigationRows: some View {
        VStack(spacing: 0) {
            WorkspaceNavigationRow(
                icon: "doc.text",
                title: "文件状态",
                count: status.map { $0.stagedCount + $0.unstagedCount + $0.untrackedCount } ?? 0,
                selected: active && model.workspaceSection == .changes
            ) {
                Task { await model.activateWorkspace(path: worktree.path, section: .changes) }
            }
            WorkspaceNavigationRow(
                icon: "clock",
                title: "历史",
                count: nil,
                selected: active && model.workspaceSection == .history
            ) {
                Task { await model.activateWorkspace(path: worktree.path, section: .history) }
            }
            WorkspaceNavigationRow(
                icon: "magnifyingglass",
                title: "搜索",
                count: nil,
                selected: active && model.workspaceSection == .search
            ) {
                Task { await model.activateWorkspace(path: worktree.path, section: .search) }
            }
        }
        .padding(.horizontal, 4)
    }
}

struct WorkspaceNavigationRow: View {
    var icon: String
    var title: String
    var count: Int?
    var selected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundStyle(selected ? Color.appAccent : Color.appSecondary)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 11, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? Color.appAccent : Color.appText)
                Spacer()
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(selected ? Color.appAccent : Color.appTertiary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.appBorder.opacity(selected ? 0.25 : 0.45), in: Capsule())
                }
            }
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(
                selected
                    ? Color.appAccentSoft
                    : (hovering ? Color.appHover.opacity(0.6) : Color.clear),
                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// Keep the old name as an alias for any placeholder/previews.
typealias SectionLabel = SidebarSectionLabel
