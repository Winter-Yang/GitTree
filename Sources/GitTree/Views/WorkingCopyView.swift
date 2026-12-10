import SwiftUI
import AppKit
import GitTreeCore

struct WorkingCopyView: View {
    @EnvironmentObject private var model: AppModel
    @State private var expandedSections: Set<String> = ["conflicted", "staged", "unstaged", "untracked"]

    private var status: RepoStatus? { model.status }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color.appBorder).frame(height: 0.7)
            if let status, totalCount(status) == 0 {
                emptyState
            } else if let status {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !status.conflictedFiles.isEmpty {
                            section("conflicted", title: "冲突", icon: "exclamationmark.triangle.fill", color: .statusConflict, files: status.conflictedFiles)
                        }
                        if !status.stagedFiles.isEmpty {
                            section("staged", title: "已暂存", icon: "checkmark.circle", color: .appGreen, files: status.stagedFiles)
                        }
                        if !status.unstagedFiles.isEmpty {
                            section("unstaged", title: "未暂存", icon: "circle.dashed", color: .appOrange, files: status.unstagedFiles)
                        }
                        if !status.untrackedFiles.isEmpty {
                            section("untracked", title: "未跟踪", icon: "questionmark.circle", color: .appTertiary, files: status.untrackedFiles)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                }
            } else {
                ProgressView().controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.appPanel)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.appAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text("工作区")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Text(model.info?.branch ?? (model.info?.detached == true ? "detached HEAD" : "当前工作树"))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.appTertiary)
            }
            if let status {
                let additions = status.files.reduce(0) { $0 + $1.additions }
                let deletions = status.files.reduce(0) { $0 + $1.deletions }
                HStack(spacing: 4) {
                    Text("\(totalCount(status)) 个变更")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                    if additions > 0 { Text("+\(additions)").foregroundStyle(Color.appGreen) }
                    if deletions > 0 { Text("-\(deletions)").foregroundStyle(Color.appRed) }
                }
                .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color.appSubtle, in: Capsule())
            }
            Spacer()
            Button {
                Task { await model.refreshStatus() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("刷新工作区")
            .accessibilityLabel("刷新工作区")
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Color.appGreen)
            Text("工作区是干净的")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color.appSecondary)
            Text("没有已暂存、未暂存、未跟踪或冲突文件。")
                .font(.system(size: 10.5))
                .foregroundStyle(Color.appTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func totalCount(_ status: RepoStatus) -> Int {
        status.files.filter { $0.kind != .ignored }.count
    }

    private func section(_ key: String, title: String, icon: String, color: Color, files: [StatusFile]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !files.isEmpty {
                Button {
                    if expandedSections.contains(key) { expandedSections.remove(key) } else { expandedSections.insert(key) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expandedSections.contains(key) ? "chevron.down" : "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.appTertiary)
                            .frame(width: 10)
                        Image(systemName: icon)
                            .font(.system(size: 10.5))
                            .foregroundStyle(color)
                        Text(title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.appSecondary)
                        Text("\(files.count)")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appTertiary)
                        Spacer()
                    }
                    .padding(.horizontal, 13)
                    .frame(height: 32)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if expandedSections.contains(key) {
                    ForEach(files) { file in
                        fileRow(file, section: key, sectionColor: color)
                    }
                }
            }
        }
    }

    private func fileRow(_ file: StatusFile, section: String, sectionColor: Color) -> some View {
        Button {
            Task { await openDiff(file, preferredStaged: section == "staged") }
        } label: {
            HStack(spacing: 8) {
                Text(file.displayStatus)
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.white)
                    .frame(width: 18, height: 18)
                    .background(Format.statusColor(file.displayStatus), in: RoundedRectangle(cornerRadius: 3))
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.path)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let orig = file.origPath, orig != file.path {
                        Text("来自 \(orig)")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Color.appTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 12)
                if file.additions > 0 || file.deletions > 0 {
                    HStack(spacing: 5) {
                        if file.additions > 0 { Text("+\(file.additions)").foregroundStyle(Color.appGreen) }
                        if file.deletions > 0 { Text("-\(file.deletions)").foregroundStyle(Color.appRed) }
                    }
                    .font(.system(size: 9.5, weight: .medium).monospacedDigit())
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if file.staged {
                Button("取消暂存") { Task { await model.toggleStage(file, staged: true) } }
            }
            if file.unstaged || file.untracked {
                Button("暂存") { Task { await model.toggleStage(file, staged: false) } }
            }
            Divider()
            Button("查看工作区差异") { Task { await openDiff(file, preferredStaged: false) } }
            if file.staged {
                Button("查看暂存区差异") { Task { await openDiff(file, preferredStaged: true) } }
            }
            if file.unstaged || file.untracked {
                Divider()
                Button("放弃工作区更改…", role: .destructive) {
                    Task { await model.discard(paths: [file.path], scope: .worktree) }
                }
            }
        }
    }

    private func openDiff(_ file: StatusFile, preferredStaged: Bool) async {
        let staged = preferredStaged && file.staged
        await model.openDiff(
            path: file.path,
            staged: staged,
            untracked: file.untracked
        )
    }
}