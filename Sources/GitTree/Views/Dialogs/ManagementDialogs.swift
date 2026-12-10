import SwiftUI
import AppKit
import GitTreeCore

struct BranchesDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""

    var body: some View {
        DialogWindow(title: "本地分支", subtitle: "检出、创建或管理分支", width: 780, height: 560) {
            VStack(spacing: 0) {
                HStack {
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(Color.appTertiary)
                        TextField("搜索分支", text: $search).textFieldStyle(.plain).font(.system(size: 11.5))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
                    Spacer()
                    Text("\(filtered.count) 个分支")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }
                .padding(.horizontal, 14)
                .frame(height: 42)

                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        sectionHeader("本地")
                        ForEach(filtered.filter { !$0.isRemote }) { branch in
                            BranchRowView(branch: branch, currentWorktree: model.worktree, onCheckout: {
                                Task { await model.checkout(branch: branch) }
                            }, onDelete: {
                                Task { await model.deleteBranch(branch, force: false) }
                            }, onCreateTag: {
                                model.openDialog(.createTag(target: branch.oid))
                            }, onRebase: {
                                let alert = NSAlert()
                                alert.messageText = "将当前分支变基到“\(branch.name)”？"
                                alert.informativeText = "会重写当前分支的提交历史。发生冲突时可继续、中止或跳过。"
                                alert.alertStyle = .warning
                                alert.addButton(withTitle: "变基")
                                alert.addButton(withTitle: "取消")
                                if alert.runModal() == .alertFirstButtonReturn {
                                    Task { await model.rebase(onto: branch) }
                                }
                            })
                        }
                        sectionHeader("远端")
                        ForEach(filtered.filter { $0.isRemote }) { branch in
                            BranchRowView(branch: branch, currentWorktree: model.worktree, onCheckout: {
                                Task { await model.checkout(branch: branch) }
                            }, onDelete: {
                                Task { await model.deleteBranch(branch, force: false) }
                            }, onCreateTag: {
                                model.openDialog(.createTag(target: branch.oid))
                            })
                        }
                        if filtered.isEmpty {
                            Text(search.isEmpty ? "没有分支" : "没有匹配的分支")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.appTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 60)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            DialogPrimaryButton(title: "新建分支…") {
                model.openDialog(.createBranch(startPoint: model.selectedCommitHash ?? "HEAD"))
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Color.appSecondary)
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 4)
    }

    private var filtered: [BranchInfo] {
        model.branches.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }
}

struct TagsDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var search = ""

    var body: some View {
        DialogWindow(title: "标签", subtitle: "标记重要的提交", width: 720, height: 500) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 10)).foregroundStyle(Color.appTertiary)
                    TextField("搜索标签", text: $search).textFieldStyle(.plain).font(.system(size: 11.5))
                    Spacer()
                    Text("\(filtered.count) 个标签").font(.system(size: 10)).foregroundStyle(Color.appTertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
                .padding(14)

                Rectangle().fill(Color.appBorder).frame(height: 0.7)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(filtered) { tag in
                            HStack(spacing: 9) {
                                Image(systemName: "tag")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.appOrange)
                                    .frame(width: 18)
                                VStack(alignment: .leading, spacing: 1) {
                                    HStack(spacing: 5) {
                                        Text(tag.name).font(.system(size: 11.5, weight: .medium))
                                        if tag.annotated {
                                            Text("附注")
                                                .font(.system(size: 8.5))
                                                .foregroundStyle(Color.appOrange)
                                                .padding(.horizontal, 4)
                                                .padding(.vertical, 1)
                                                .background(Color.appOrange.opacity(0.1), in: Capsule())
                                        }
                                    }
                                    Text(tag.subject).font(.system(size: 9.5)).foregroundStyle(Color.appTertiary).lineLimit(1)
                                }
                                Spacer()
                                Text(Format.shortHash(tag.targetOid))
                                    .font(AppFont.monoSmall)
                                    .foregroundStyle(Color.appTertiary)
                                if let date = tag.date {
                                    Text(Format.relative(date))
                                        .font(.system(size: 9.5))
                                        .foregroundStyle(Color.appTertiary)
                                        .frame(width: 62, alignment: .trailing)
                                }
                                Menu {
                                    Button("删除本地标签", role: .destructive) {
                                        Task { await model.deleteTag(tag, remote: nil) }
                                    }
                                    ForEach(model.remotes) { remote in
                                        Button("从 \(remote.name) 删除") {
                                            Task { await model.deleteTag(tag, remote: remote.name) }
                                        }
                                    }
                                    Divider()
                                    Button("复制标签名") { model.copyToPasteboard(tag.name) }
                                    Button("复制目标哈希") { model.copyToPasteboard(tag.targetOid) }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.system(size: 10))
                                        .foregroundStyle(Color.appTertiary)
                                        .frame(width: 20, height: 20)
                                }
                                .menuStyle(.borderlessButton)
                                .menuIndicator(.hidden)
                                .fixedSize()
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 42)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(Color.appBorder.opacity(0.5)).frame(height: 0.5).padding(.leading, 40)
                            }
                        }
                        if filtered.isEmpty {
                            Text("还没有标签")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.appTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 60)
                        }
                    }
                }
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            DialogPrimaryButton(title: "新建标签…") {
                model.openDialog(.createTag(target: model.selectedCommitHash ?? "HEAD"))
            }
        }
    }

    private var filtered: [TagInfo] {
        model.tags.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }
    }
}

struct RemotesDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: RemoteInfo?
    @State private var name = ""
    @State private var url = ""
    @State private var pushUrl = ""
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "远程仓库", subtitle: "配置抓取与推送地址", width: 720, height: 510) {
            HStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.remotes) { remote in
                            Button {
                                editing = remote
                                name = remote.name
                                url = remote.url
                                pushUrl = remote.pushUrl ?? ""
                                error = nil
                            } label: {
                                HStack(spacing: 9) {
                                    Image(systemName: "network")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Color.appAccent)
                                        .frame(width: 20)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(remote.name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.appText)
                                        Text(remote.url).font(AppFont.monoSmall).foregroundStyle(Color.appTertiary).lineLimit(1)
                                    }
                                    Spacer()
                                    if editing?.name == remote.name {
                                        Image(systemName: "checkmark").font(.system(size: 9)).foregroundStyle(Color.appAccent)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(editing?.name == remote.name ? Color.appSelection : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.horizontal, 8)
                        }
                        if model.remotes.isEmpty {
                            Text("没有配置远端")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.appTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 70)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .frame(width: 280)
                .background(Color.appSubtle.opacity(0.45))

                Rectangle().fill(Color.appBorder).frame(width: 0.7)

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(editing == nil ? "添加远端" : "编辑 \(editing!.name)")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        if editing != nil {
                            Button("新建") {
                                editing = nil
                                name = ""
                                url = ""
                                pushUrl = ""
                            }
                            .buttonStyle(.borderless)
                            .font(.system(size: 10.5))
                        }
                    }
                    FormTextField(label: "名称", text: $name, placeholder: "origin", mono: true)
                    FormTextField(label: "抓取地址", text: $url, placeholder: "https://… 或 git@…", mono: true)
                    FormTextField(label: "推送地址", text: $pushUrl, placeholder: "留空则与抓取地址相同", mono: true)
                    if let error { DialogErrorBanner(message: error) }
                    else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                    DialogHint(text: "凭据由系统钥匙串或 SSH Agent 管理，GitTree 不会保存密码或令牌。")
                    Spacer()
                    HStack {
                        if let editing {
                            Button("移除远端", role: .destructive) {
                                Task { await model.removeRemote(editing); self.editing = nil; name = ""; url = ""; pushUrl = "" }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Spacer()
                        Button(editing == nil ? "添加" : "保存") {
                            save()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || url.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
                .padding(16)
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
        }
    }

    private func save() {
        error = nil
        model.lastError = nil
        Task {
            let ok: Bool
            if let editing {
                ok = await model.setRemoteUrl(editing, url: url, pushUrl: pushUrl)
            } else {
                ok = await model.addRemote(name: name, url: url, pushUrl: pushUrl)
            }
            if ok {
                self.editing = nil
                name = ""
                url = ""
                pushUrl = ""
            } else {
                error = model.lastError
            }
        }
    }
}

struct StashesDialog: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DialogWindow(title: "已贮藏", subtitle: "应用或删除工作区贮藏", width: 700, height: 470) {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.stashes) { stash in
                        HStack(spacing: 9) {
                            Image(systemName: "archivebox")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.appPurple)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(stash.message)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Color.appText)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(stash.selector).font(AppFont.monoSmall).foregroundStyle(Color.appTertiary)
                                    if let branch = stash.branch {
                                        Text("·").foregroundStyle(Color.appTertiary)
                                        Text(branch).font(AppFont.monoSmall).foregroundStyle(Color.appTertiary)
                                    }
                                    Text("·").foregroundStyle(Color.appTertiary)
                                    Text(Format.relative(stash.date)).font(.system(size: 9.5)).foregroundStyle(Color.appTertiary)
                                }
                            }
                            Spacer()
                            Button("应用") { Task { await model.stashApply(stash, pop: false) } }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Button("弹出") { Task { await model.stashApply(stash, pop: true) } }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            Menu {
                                Button("删除贮藏", role: .destructive) { Task { await model.stashDrop(stash) } }
                                Divider()
                                Button("复制 OID") { model.copyToPasteboard(stash.oid) }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Color.appTertiary)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.appBorder.opacity(0.5)).frame(height: 0.5).padding(.leading, 42)
                        }
                    }
                    if model.stashes.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "archivebox").font(.system(size: 26, weight: .light)).foregroundStyle(Color.appTertiary)
                            Text("没有贮藏记录").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.appSecondary)
                            Text("在提交面板中贮藏当前更改后会显示在这里。")
                                .font(.system(size: 10.5)).foregroundStyle(Color.appTertiary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                    }
                }
            }
        } footer: {
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            DialogPrimaryButton(title: "贮藏当前更改…") { model.openDialog(.stash) }
        }
    }
}

struct WorktreesDialog: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DialogWindow(title: "管理工作树", subtitle: "同一仓库的多个检出目录", width: 760, height: 520) {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(model.info?.worktrees ?? []) { worktree in
                        HStack(spacing: 10) {
                            Image(systemName: worktree.isMain ? "shippingbox" : "arrow.triangle.branch")
                                .font(.system(size: 13))
                                .foregroundStyle(worktree.path == model.worktree ? Color.appAccent : Color.appSecondary)
                                .frame(width: 26, height: 26)
                                .background(Color.appAccentSoft, in: RoundedRectangle(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(worktree.displayName)
                                        .font(.system(size: 12, weight: .medium))
                                    if worktree.path == model.worktree {
                                        Text("当前").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Color.appAccent)
                                            .padding(.horizontal, 4).padding(.vertical, 1)
                                            .background(Color.appAccent.opacity(0.1), in: Capsule())
                                    }
                                    if worktree.prunable {
                                        Text("路径不可用").font(.system(size: 8.5)).foregroundStyle(Color.appOrange)
                                    }
                                    if worktree.locked {
                                        Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(Color.appOrange)
                                    }
                                }
                                HStack(spacing: 6) {
                                    if let branch = worktree.branch {
                                        Text(branch).font(AppFont.monoSmall).foregroundStyle(Color.appSecondary)
                                    }
                                    Text(worktree.path)
                                        .font(AppFont.monoSmall)
                                        .foregroundStyle(Color.appTertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer()
                            Button("定位") {
                                if worktree.path != model.worktree {
                                    Task { await model.switchWorktree(worktree.path) }
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(worktree.prunable || worktree.path == model.worktree)
                            Button("移除") {
                                Task { await model.removeWorktree(worktree) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(worktree.isMain)

                            Menu {
                                Button("在 Finder 中显示") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: worktree.path)])
                                }
                                Button("复制路径") { model.copyToPasteboard(worktree.path) }
                                Divider()
                                Button("移除工作树…", role: .destructive) {
                                    Task { await model.removeWorktree(worktree) }
                                }
                                .disabled(worktree.isMain)
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Color.appTertiary)
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(.hidden)
                            .fixedSize()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Color.appSubtle.opacity(0.35), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.appBorder.opacity(0.7), lineWidth: 0.7))
                    }
                }
                .padding(14)
            }
        } footer: {
            Button("清理失效记录") { Task { await model.pruneWorktrees() } }
                .buttonStyle(.bordered)
                .controlSize(.small)
            DialogSecondaryButton(title: "关闭") { model.closeDialog() }
            DialogPrimaryButton(title: "添加工作树…") { model.openDialog(.addWorktree) }
        }
    }
}

struct AddWorktreeDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var path = ""
    @State private var name = ""
    @State private var branch = ""
    @State private var createBranch = true
    @State private var startPoint = "HEAD"
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "添加工作树", subtitle: "为当前仓库创建另一个检出目录", width: 600, height: 420) {
            VStack(alignment: .leading, spacing: 14) {
                FormTextField(label: "显示名称", text: $name, placeholder: "可选，仅用于界面")
                DirectoryChooserRow(label: "目录", path: $path, placeholder: "选择新的工作树目录")
                FormTextField(label: "分支", text: $branch, placeholder: "feature/my-work", mono: true)
                DialogCheckbox(title: "创建新分支", isOn: $createBranch)
                if createBranch {
                    FormTextField(label: "起点", text: $startPoint, placeholder: "HEAD 或分支名", mono: true)
                }
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                DialogHint(text: "同一分支不能在两个工作树中同时检出。添加后可从左侧直接切换。")
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "添加", disabled: path.isEmpty || branch.trimmingCharacters(in: .whitespaces).isEmpty) {
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.addWorktree(path: path, branch: branch, createBranch: createBranch, startPoint: startPoint)
                    if ok {
                        if !name.trimmingCharacters(in: .whitespaces).isEmpty {
                            StateStore.shared.mutate { state in state.worktreeAliases[path] = name }
                        }
                        model.closeDialog()
                    } else {
                        error = model.lastError
                    }
                }
            }
        }
    }
}