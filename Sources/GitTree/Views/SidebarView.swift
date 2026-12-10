import SwiftUI
import AppKit
import GitTreeCore

struct SidebarView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    workspaceHeader
                    if model.info != nil {
                        workspaceNav
                        WorkspaceResourcesView(worktreePath: model.worktree ?? "", isActive: true)
                    } else {
                        emptyState
                    }
                    Spacer(minLength: 12)
                }
                .padding(.bottom, 12)
            }

            footer
        }
        .background(Color.appSidebar)
        .focusSection()
    }

    private var workspaceHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "display")
                .font(.system(size: 11, weight: .medium))
            Text("WORKSPACE")
                .font(.system(size: 11, weight: .semibold))
                .kerning(0.7)
            Spacer()
        }
        .foregroundStyle(Color.appSecondary)
        .padding(.horizontal, 14)
        .frame(height: 32)
    }

    private var workspaceNav: some View {
        VStack(spacing: 1) {
            navRow("文件状态", section: .changes)
            navRow("历史", section: .history)
            navRow("搜索", section: .search)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 5)
    }

    private func navRow(_ title: String, section: WorkspaceSection) -> some View {
        let selected = model.workspaceSection == section
        return Button {
            Task { await model.activateWorkspace(section: section) }
        } label: {
            HStack(spacing: 0) {
                Text(title)
                    .font(.system(size: 13.5, weight: selected ? .medium : .regular))
                    .foregroundStyle(Color.appText)
                Spacer()
            }
            .padding(.leading, 22)
            .padding(.trailing, 8)
            .frame(height: 29)
            .background(
                selected ? Color.appHover : Color.clear,
                in: RoundedRectangle(cornerRadius: 4, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "shippingbox")
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Color.appTertiary)
            Text("没有打开仓库")
                .font(.system(size: 12))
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

    private var footer: some View {
        HStack(spacing: 8) {
            Button {
                model.openDialog(.addWorktree)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                    Text("添加工作树")
                        .font(.system(size: 12))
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
        .frame(height: 34)
        .background(Color.appSubtle)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
        }
    }
}

struct SidebarSectionLabel: View {
    var title: String
    var english: String
    var count: Int? = nil

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.appSecondary)
            Text(english)
                .font(.system(size: 9.5, weight: .regular))
                .kerning(0.4)
                .foregroundStyle(Color.appTertiary)
            if let count {
                Text("\(count)")
                    .font(.system(size: 9, weight: .regular))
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
            WorkspaceResourcesView(worktreePath: path, isActive: active)
        }
        .padding(.vertical, 3)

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
                .foregroundStyle(Color.appSecondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(info.name)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                Text(info.branch ?? (info.detached ? "detached HEAD" : "空仓库"))
                    .font(.system(size: 11))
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
                .font(.system(size: 9, weight: .regular))
                .foregroundStyle(Color.appSecondary)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Color.appBorder.opacity(0.55), in: Capsule())
        }
    }

}

struct WorktreeCard: View {
    @EnvironmentObject private var model: AppModel
    let worktree: WorktreeInfo

    private var active: Bool { model.worktree == worktree.path }
    private var status: RepoStatus? { model.status(for: worktree) }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            header
            WorkspaceResourcesView(worktreePath: worktree.path, isActive: active)
        }
        .padding(.vertical, 3)
        .overlay(alignment: .leading) {
            if active {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.appAccent)
                    .frame(width: 2)
                    .padding(.vertical, 5)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 11))
                .foregroundStyle(Color.appSecondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(worktree.displayName)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                if let branch = worktree.branch {
                    Text(branch)
                        .font(.system(size: 11))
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
                    .font(.system(size: 9, weight: .regular))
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

}

// Keep the old name as an alias for any placeholder/previews.
typealias SectionLabel = SidebarSectionLabel