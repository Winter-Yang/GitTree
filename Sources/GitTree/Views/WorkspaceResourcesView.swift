import SwiftUI
import AppKit
import GitTreeCore

struct WorkspaceResourcesView: View {
    @EnvironmentObject private var model: AppModel
    let worktreePath: String
    let isActive: Bool

    @State private var resourcesExpanded = false
    @State private var expandedSections: Set<ResourceSection> = [.branches]
    @State private var expandedFolders: Set<String> = []
    @State private var expandedRemotes: Set<String> = []

    private enum ResourceSection: String, Hashable {
        case branches
        case tags
        case remotes
        case more
    }

    private enum BranchEntry: Identifiable {
        case folder(String, [BranchInfo])
        case branch(BranchInfo)

        var id: String {
            switch self {
            case .folder(let name, _): return "folder:\(name)"
            case .branch(let branch): return "branch:\(branch.id)"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) { resourcesExpanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: resourcesExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 7.5, weight: .bold))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 9)
                    Image(systemName: "tray.full")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appSecondary)
                    Text("仓库资源")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.appSecondary)
                    Spacer()
                }
                .padding(.horizontal, 9)
                .frame(height: 27)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if resourcesExpanded {
                HStack(alignment: .top, spacing: 0) {
                    Rectangle()
                        .fill(Color.appBorder.opacity(0.55))
                        .frame(width: 1)
                        .padding(.leading, 17)
                    VStack(alignment: .leading, spacing: 0) {
                        branchesSection
                        tagsSection
                        remotesSection
                        moreSection
                    }
                    .padding(.trailing, 4)
                    .padding(.bottom, 4)
                }
            }
        }
        .onAppear {
            resourcesExpanded = isActive
            if isActive, let branch = model.info?.branch, branch.contains("/") {
                expandedFolders.insert("local:" + String(branch.split(separator: "/").first ?? ""))
            }
        }
        .onChange(of: isActive) { _, active in
            // Keep the sidebar compact: only the active worktree keeps its
            // resource tree open. The user can still expand an inactive one.
            withAnimation(.easeInOut(duration: 0.14)) {
                resourcesExpanded = active
            }
            if active, let branch = model.info?.branch, branch.contains("/") {
                expandedFolders.insert("local:" + String(branch.split(separator: "/").first ?? ""))
            }
        }
    }

    // MARK: - Branches

    private var localBranches: [BranchInfo] {
        model.branches.filter { !$0.isRemote }.sorted {
            if $0.isCurrent != $1.isCurrent { return $0.isCurrent }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private var branchesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(
                .branches,
                title: "分支",
                icon: "arrow.triangle.branch",
                count: model.branches.count,
                plusHelp: "新建分支…"
            ) {
                Task {
                    await activateIfNeeded()
                    model.openDialog(.createBranch(startPoint: "HEAD"))
                }
            }
            if expandedSections.contains(.branches) {
                ForEach(branchEntries(localBranches, scope: "local")) { entry in
                    switch entry {
                    case .folder(let name, let branches):
                        folderRow(scope: "local", name: name, branches: branches)
                    case .branch(let branch):
                        branchRow(branch, displayName: branch.name, depth: 1)
                    }
                }
                ForEach(model.remotes) { remote in
                    let branches = remoteBranches(remote)
                    if !branches.isEmpty {
                        remoteBranchGroup(remote, branches: branches)
                    }
                }
                if model.branches.isEmpty {
                    emptyRow("没有分支")
                }
            }
        }
    }

    private func folderRow(scope: String, name: String, branches: [BranchInfo]) -> some View {
        let key = scope + ":" + name
        let expanded = expandedFolders.contains(key)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if expanded { expandedFolders.remove(key) } else { expandedFolders.insert(key) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 8)
                    Image(systemName: expanded ? "folder.fill" : "folder")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appSecondary)
                    Text(name)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.appText)
                        .lineLimit(1)
                    Spacer()
                    Text("\(branches.count)")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }
                .padding(.leading, 17)
                .padding(.trailing, 7)
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded {
                ForEach(branches) { branch in
                    branchRow(branch, displayName: branchDisplayName(branch), depth: 3)
                }
            }
        }
    }

    private func remoteBranches(_ remote: RemoteInfo) -> [BranchInfo] {
        model.branches
            .filter { $0.isRemote && $0.remoteName == remote.name }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func remoteBranchGroup(_ remote: RemoteInfo, branches: [BranchInfo]) -> some View {
        let key = "remoteGroup:" + remote.name
        let expanded = expandedRemotes.contains(remote.name)
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                if expanded { expandedRemotes.remove(remote.name) } else { expandedRemotes.insert(remote.name) }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 8)
                    Image(systemName: "cloud")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.appSecondary)
                    Text(remote.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.appText)
                        .lineLimit(1)
                    Spacer()
                    Text("\(branches.count)")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }
                .padding(.leading, 17)
                .padding(.trailing, 7)
                .frame(height: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(remote.url)
            if expanded {
                ForEach(branchEntries(branches, scope: key)) { entry in
                    switch entry {
                    case .folder(let name, let children):
                        folderRow(scope: key, name: name, branches: children)
                    case .branch(let branch):
                        branchRow(branch, displayName: branchDisplayName(branch), depth: 3)
                    }
                }
            }
        }
    }

    private func branchRow(_ branch: BranchInfo, displayName: String, depth: Int) -> some View {
        let current = !branch.isRemote && model.worktree == worktreePath && model.info?.branch == branch.name
        return Button {
            guard !current else { return }
            Task {
                await activateIfNeeded()
                await model.checkout(branch: branch)
            }
        } label: {
            HStack(spacing: 5) {
                if current {
                    Circle()
                        .fill(Color.appAccent)
                        .frame(width: 7, height: 7)
                        .frame(width: 13)
                } else {
                    Spacer().frame(width: 13)
                }
                Text(displayName)
                    .font(.system(size: 11.5, weight: current ? .medium : .regular))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if branch.worktreePath != nil && !current {
                    Image(systemName: "rectangle.split.2x1")
                        .font(.system(size: 8.5))
                        .foregroundStyle(Color.appTertiary)
                        .help("已被某个工作树检出")
                }
                Spacer(minLength: 2)
                if branch.ahead > 0 {
                    Text("\(branch.ahead)↑")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(Color.appGreen)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.appGreen.opacity(0.1), in: Capsule())
                }
                if branch.behind > 0 {
                    Text("\(branch.behind)↓")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(Color.appSecondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.appBorder.opacity(0.45), in: Capsule())
                }
            }
            .padding(.leading, CGFloat(depth) * 7 + 17)
            .padding(.trailing, 7)
            .frame(height: 24)
            .background(Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(branch.upstream.map { "\(branch.name) ← \($0)" } ?? branch.name)
        .contextMenu {
            Button("检出") {
                Task { await activateIfNeeded(); await model.checkout(branch: branch) }
            }
            if let path = branch.worktreePath, path != worktreePath {
                Button("切换到占用此分支的工作树") {
                    Task { await model.switchWorktree(path) }
                }
            }
            Divider()
            Button("新建分支…") {
                Task { await activateIfNeeded(); model.openDialog(.createBranch(startPoint: branch.name)) }
            }
            if !branch.isRemote {
                Button("重命名…") {
                    Task { await activateIfNeeded(); promptRename(branch) }
                }
            }
            Button(branch.isRemote ? "删除远端分支…" : "删除分支…", role: .destructive) {
                Task { await activateIfNeeded(); await model.deleteBranch(branch, force: false) }
            }
            Divider()
            Button("管理分支…") {
                Task { await activateIfNeeded(); model.openDialog(.branches) }
            }
            Button("复制名称") { model.copyToPasteboard(branch.name) }
        }
    }

    // MARK: - Tags

    private var tagsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(
                .tags,
                title: "标签",
                icon: "tag",
                count: model.tags.count,
                plusHelp: "新建标签…"
            ) {
                Task {
                    await activateIfNeeded()
                    model.openDialog(.createTag(target: "HEAD"))
                }
            }
            if expandedSections.contains(.tags) {
                ForEach(model.tags.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { tag in
                    Button {
                        Task {
                            await activateIfNeeded()
                            model.workspaceSection = .history
                            await model.selectCommit(tag.targetOid)
                            model.showLog()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "tag")
                                .font(.system(size: 9))
                                .foregroundStyle(Color.appSecondary)
                                .frame(width: 12)
                            Text(tag.name)
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color.appText)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.leading, 24)
                        .padding(.trailing, 7)
                        .frame(height: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tag.subject)
                    .contextMenu {
                        Button("在历史中查看") {
                            Task { await activateIfNeeded(); model.workspaceSection = .history; await model.selectCommit(tag.targetOid); model.showLog() }
                        }
                        Button("从标签创建分支…") {
                            Task { await activateIfNeeded(); model.openDialog(.createBranch(startPoint: tag.name)) }
                        }
                        Divider()
                        Button("管理标签…") {
                            Task { await activateIfNeeded(); model.openDialog(.tags) }
                        }
                        Button("复制名称") { model.copyToPasteboard(tag.name) }
                    }
                }
                if model.tags.isEmpty {
                    emptyRow("没有标签")
                }
            }
        }
    }

    // MARK: - Remotes

    private var remotesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(
                .remotes,
                title: "远端",
                icon: "cloud",
                count: model.remotes.count,
                plusHelp: "管理远端…"
            ) {
                Task {
                    await activateIfNeeded()
                    model.openDialog(.repoSettings(.remotes))
                }
            }
            if expandedSections.contains(.remotes) {
                ForEach(model.remotes) { remote in
                    remoteRow(remote)
                }
                if model.remotes.isEmpty {
                    emptyRow("没有配置远端")
                }
            }
        }
    }

    private func remoteRow(_ remote: RemoteInfo) -> some View {
        let branches = remoteBranches(remote)
        return Button {
            Task {
                await activateIfNeeded()
                await model.fetch(remote: remote.name, all: false, prune: false, tags: false)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "cloud")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 14)
                Text(remote.name)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                Spacer()
                Text("\(branches.count)")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.appTertiary)
            }
            .padding(.leading, 24)
            .padding(.trailing, 7)
            .frame(height: 25)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("点击抓取 \(remote.name)")
        .contextMenu {
            Button("抓取 \(remote.name)") {
                Task { await activateIfNeeded(); await model.fetch(remote: remote.name, all: false, prune: false, tags: false) }
            }
            Button("管理远端…") {
                Task { await activateIfNeeded(); model.openDialog(.repoSettings(.remotes)) }
            }
            Button("复制 URL") { model.copyToPasteboard(remote.url) }
        }
    }

    // MARK: - More

    private var moreSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader(.more, title: "更多", icon: "ellipsis.circle", count: nil, plusHelp: nil, plusAction: nil)
            if expandedSections.contains(.more) {
                moreRow(icon: "shippingbox", title: "子模块", count: model.submodules.count) {
                    model.openDialog(.submodules)
                }
                moreRow(icon: "archivebox", title: "已贮藏", count: model.stashes.count) {
                    model.openDialog(.stashes)
                }
                moreRow(icon: "clock.arrow.circlepath", title: "Reflog", count: nil) {
                    model.openDialog(.reflog)
                }
                moreRow(icon: "arrow.up.arrow.down.square", title: "Git LFS", count: model.lfsStatus?.files.count ?? 0) {
                    model.openDialog(.lfs)
                }
                moreRow(icon: "arrow.triangle.branch", title: "Git Flow", count: model.gitFlowStatus?.branches.count ?? 0) {
                    model.openDialog(.gitFlow)
                }
                moreRow(icon: "arrow.left.and.right", title: "Bisect", count: 0) {
                    model.openDialog(.bisect)
                }
                moreRow(icon: "list.bullet.rectangle", title: "操作记录", count: model.tasks.filter { $0.state == .running }.count) {
                    model.openDialog(.operations)
                }
            }
        }
    }

    private func moreRow(icon: String, title: String, count: Int?, action: @escaping () -> Void) -> some View {
        Button {
            Task {
                await activateIfNeeded()
                action()
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appSecondary)
                    .frame(width: 12)
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.appText)
                Spacer()
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }
            }
            .padding(.leading, 24)
            .padding(.trailing, 7)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Shared rows

    private func sectionHeader(
        _ section: ResourceSection,
        title: String,
        icon: String,
        count: Int?,
        plusHelp: String?,
        plusAction: (() -> Void)?
    ) -> some View {
        let expanded = expandedSections.contains(section)
        return HStack(spacing: 4) {
            Button {
                if expanded { expandedSections.remove(section) } else { expandedSections.insert(section) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 8)
                    Image(systemName: icon)
                        .font(.system(size: 9))
                        .foregroundStyle(Color.appSecondary)
                        .frame(width: 12)
                    Text(title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.appSecondary)
                    if let count {
                        Text("\(count)")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appTertiary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let plusAction, let plusHelp {
                Button(action: plusAction) {
                    Image(systemName: "plus")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(Color.appTertiary)
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(plusHelp)
                .accessibilityLabel(plusHelp)
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, 5)
        .frame(height: 26)
    }

    private func emptyRow(_ text: String, indent: CGFloat = 24) -> some View {
        Text(text)
            .font(.system(size: 10.5))
            .foregroundStyle(Color.appTertiary)
            .padding(.leading, indent)
            .frame(height: 22)
    }

    private func branchEntries(_ branches: [BranchInfo], scope: String) -> [BranchEntry] {
        var result: [BranchEntry] = []
        var folderIndexes: [String: Int] = [:]
        for branch in branches {
            let display = branchDisplayName(branch)
            let parts = display.split(separator: "/").map(String.init)
            guard parts.count > 1, let folder = parts.first else {
                result.append(.branch(branch))
                continue
            }
            if let index = folderIndexes[folder], case .folder(let name, var list) = result[index] {
                list.append(branch)
                result[index] = .folder(name, list)
            } else {
                folderIndexes[folder] = result.count
                result.append(.folder(folder, [branch]))
            }
        }
        return result
    }

    private func branchDisplayName(_ branch: BranchInfo) -> String {
        guard branch.isRemote, let remote = branch.remoteName, branch.name.hasPrefix(remote + "/") else {
            return branch.name
        }
        return String(branch.name.dropFirst(remote.count + 1))
    }

    // MARK: - Actions

    private func activateIfNeeded() async {
        if model.worktree != worktreePath {
            await model.switchWorktree(worktreePath)
        }
    }

    private func promptRename(_ branch: BranchInfo) {
        let alert = NSAlert()
        alert.messageText = "重命名分支"
        alert.informativeText = "为 \(branch.name) 输入新名称"
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = branch.name
        alert.accessoryView = field
        alert.addButton(withTitle: "重命名")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != branch.name else { return }
        Task { await model.renameBranch(branch, to: name) }
    }
}