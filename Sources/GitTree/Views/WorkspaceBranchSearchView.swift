import SwiftUI
import GitTreeCore

struct WorkspaceBranchSearchView: View {
    @EnvironmentObject private var model: AppModel
    let worktreePath: String
    let isActive: Bool
    @State private var query = ""
    @FocusState private var focused: Bool

    private var localBranches: [BranchInfo] {
        model.branches.filter { !$0.isRemote }.sorted {
            if $0.isCurrent != $1.isCurrent { return $0.isCurrent }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private var results: [BranchInfo] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return Array(localBranches.prefix(4)) }
        return model.branches
            .filter { $0.name.localizedCaseInsensitiveContains(value) }
            .sorted {
                if $0.isCurrent != $1.isCurrent { return $0.isCurrent }
                return $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
    }

    private var isFiltering: Bool {
        !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
                TextField("搜索分支", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11))
                    .focused($focused)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.appTertiary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除分支搜索")
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.appSubtle.opacity(0.55), in: RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.appBorder.opacity(0.6), lineWidth: 0.7))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)

            if results.isEmpty {
                Text(isFiltering ? "没有匹配的分支" : "没有本地分支")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
                    .padding(.horizontal, 12)
                    .frame(height: 24)
            } else {
                ForEach(results.prefix(8)) { branch in
                    branchRow(branch)
                }
                if isFiltering, results.count > 8 {
                    Text("还有 \(results.count - 8) 个匹配分支")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.horizontal, 15)
                        .frame(height: 20)
                } else if !isFiltering, localBranches.count > 4 {
                    Text("还有 \(localBranches.count - 4) 个分支在仓库资源中")
                        .font(.system(size: 9))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.horizontal, 15)
                        .frame(height: 18)
                }
            }
        }
    }

    private func branchRow(_ branch: BranchInfo) -> some View {
        let current = !branch.isRemote && model.worktree == worktreePath && model.info?.branch == branch.name
        let displayName = branch.name
        return Button {
            guard !current else { return }
            query = ""
            focused = false
            Task {
                if model.worktree != worktreePath { await model.switchWorktree(worktreePath) }
                await model.checkout(branch: branch)
            }
        } label: {
            HStack(spacing: 5) {
                if current {
                    Circle().fill(Color.appAccent).frame(width: 6, height: 6).frame(width: 12)
                } else {
                    Spacer().frame(width: 12)
                }
                Text(displayName)
                    .font(.system(size: 11, weight: current ? .medium : .regular))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if branch.isRemote {
                    Text(branch.remoteName ?? "remote")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.appBorder.opacity(0.35), in: Capsule())
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .frame(height: 23)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}