import SwiftUI
import GitTreeCore
import AppKit

struct CloneDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var url = ""
    @State private var target = ""
    @State private var recursive = false
    @State private var error: String?
    @State private var testing = false
    @State private var testMessage: String?
    @State private var testOK: Bool?

    var body: some View {
        DialogWindow(
            title: "克隆仓库",
            subtitle: "从远端克隆一个完整的 Git 仓库",
            width: 620,
            height: 470
        ) {
            ZStack {
                VStack(alignment: .leading, spacing: 14) {
                    FormTextField(label: "仓库地址", text: $url, placeholder: "https://github.com/user/repo.git 或 git@github.com:user/repo.git")
                    HStack(spacing: 8) {
                        Button(testing ? "测试中…" : "测试连接") { Task { await testConnection() } }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty || testing)
                        if let testMessage {
                            Text(testMessage)
                                .font(.system(size: 10))
                                .foregroundStyle(testOK == true ? Color.appGreen : Color.appOrange)
                                .lineLimit(2)
                                .truncationMode(.tail)
                        }
                        Spacer()
                    }
                    DirectoryChooserRow(label: "目标目录", path: $target, placeholder: "选择克隆到的目录")
                    DialogCheckbox(title: "同时克隆子模块", isOn: $recursive)
                    if let error {
                        DialogErrorBanner(message: error)
                    } else if let lastError = model.lastError {
                        DialogErrorBanner(message: lastError)
                    }
                    DialogHint(text: "客户端会在目标目录中创建仓库。如果目录已存在且不为空，克隆会停止，不会覆盖现有文件。")
                    Spacer()
                }
                .padding(18)

                if model.cloneInProgress {
                    Color.appPanel.opacity(0.94)
                    VStack(spacing: 12) {
                        if let progress = model.cloneProgress, let percent = progress.percent {
                            ProgressView(value: Double(percent) / 100.0)
                                .frame(width: 260)
                            Text("\(progress.phase) · \(percent)%")
                                .font(.system(size: 12, weight: .medium))
                        } else {
                            ProgressView().controlSize(.small)
                            Text(model.cloneProgress?.phase ?? "正在克隆…")
                                .font(.system(size: 12, weight: .medium))
                        }
                        if let detail = model.cloneProgress?.detail {
                            Text(detail)
                                .font(AppFont.monoSmall)
                                .foregroundStyle(Color.appSecondary)
                                .lineLimit(1)
                                .frame(maxWidth: 420)
                        }
                        Text("克隆大仓库可能需要几分钟")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appTertiary)
                    }
                    .padding(24)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
            }
        } footer: {
            if model.cloneInProgress {
                DialogSecondaryButton(title: "取消克隆") { model.cancelClone() }
            } else {
                DialogSecondaryButton(title: "取消") { model.closeDialog() }
            }
            DialogPrimaryButton(title: "克隆", disabled: url.trimmingCharacters(in: .whitespaces).isEmpty || target.isEmpty || model.cloneInProgress || testing) {
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.cloneRepository(url: url, directory: target, recursive: recursive)
                    if !ok { error = model.lastError }
                }
            }
        }
        .onAppear {
            if target.isEmpty {
                let base = model.settings.defaultProjectDir ?? (NSHomeDirectory() + "/Desktop")
                target = base
            }
        }
        .onChange(of: url) { _, newValue in
            testMessage = nil
            testOK = nil
            guard !newValue.isEmpty else { return }
            let base = model.settings.defaultProjectDir ?? (NSHomeDirectory() + "/Desktop")
            let name = repositoryName(from: newValue)
            let defaultTarget = URL(fileURLWithPath: base).appendingPathComponent(name).path
            if target.isEmpty || target == base { target = defaultTarget }
        }
    }

    private func testConnection() async {
        testing = true
        testMessage = nil
        testOK = nil
        let result = await model.testRemoteConnection(url: url)
        testOK = result.ok
        testMessage = result.message
        testing = false
    }

    private func repositoryName(from value: String) -> String {
        var name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.hasSuffix("/") { name.removeLast() }
        name = name.replacingOccurrences(of: ".git", with: "")
        return (name as NSString).lastPathComponent.isEmpty ? "repository" : (name as NSString).lastPathComponent
    }
}

struct InitRepositoryDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var path = ""
    @State private var branch = "main"
    @State private var readme = true
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "新建仓库", subtitle: "在一个空目录中初始化 Git 仓库", width: 600, height: 380) {
            VStack(alignment: .leading, spacing: 14) {
                DirectoryChooserRow(label: "目录", path: $path, placeholder: "选择一个空目录")
                FormTextField(label: "初始分支", text: $branch, placeholder: "main", mono: true)
                DialogCheckbox(title: "创建 README.md", isOn: $readme)
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                DialogHint(text: "只会初始化空目录。已有文件不会被删除，也不会自动创建提交。")
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "创建仓库", disabled: path.isEmpty || branch.trimmingCharacters(in: .whitespaces).isEmpty) {
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.initializeRepository(path: path, branch: branch, readme: readme)
                    if !ok { error = model.lastError }
                }
            }
        }
    }
}

struct PushDialog: View {
    @EnvironmentObject private var model: AppModel
    var commitCreated: Bool
    @State private var remote = ""
    @State private var branch = ""
    @State private var remoteBranch = ""
    @State private var setUpstream = false
    @State private var force = false
    @State private var pushTags = false
    @State private var pushAll = false
    @State private var error: String?
    @State private var initialized = false

    var body: some View {
        DialogWindow(title: "推送", subtitle: "确认推送的远端、分支与范围", width: 600, height: 530) {
            VStack(alignment: .leading, spacing: 14) {
                if commitCreated {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.appGreen)
                        Text("本地提交已创建，现在可以推送到远端。")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.appSecondary)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appGreen.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                }

                HStack(spacing: 10) {
                    FormLabel(text: "本地分支")
                    Text(branch.isEmpty ? (model.info?.branch ?? "—") : branch)
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                    Text("\(aheadCount) 个待推送提交")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appTertiary)
                }

                HStack(spacing: 10) {
                    FormLabel(text: "目标远端")
                    if model.remotes.isEmpty {
                        Text("尚未配置远端")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.appOrange)
                        Button("打开仓库设置…") { model.openDialog(.repoSettings(.remotes)) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    } else {
                        Picker("", selection: $remote) {
                            ForEach(model.remotes) { item in
                                Text(item.name).tag(item.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }
                }

                HStack(spacing: 10) {
                    FormLabel(text: "远端分支")
                    TextField("与本地分支同名", text: $remoteBranch)
                        .textFieldStyle(.plain)
                        .font(AppFont.mono)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                        .disabled(pushAll)
                }

                DialogCheckbox(title: "设置此分支的上游", isOn: $setUpstream)
                    .disabled(pushAll)
                DialogCheckbox(title: "使用 --force-with-lease（仅在你确认需要时）", isOn: $force)
                DialogCheckbox(title: "同时推送所有标签（--tags）", isOn: $pushTags)
                DialogCheckbox(title: "推送所有本地分支（--all）", isOn: $pushAll)
                if pushAll {
                    DialogHint(text: "所有本地分支都会被推送，目标分支与设置上游选项不生效。", icon: "exclamationmark.triangle")
                }

                if force {
                    DialogHint(text: "强制推送会覆盖远端历史。GitTree 使用 force-with-lease，只在远端没有他人新提交时成功。", icon: "exclamationmark.triangle")
                }

                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }

                if let info = model.info, let upstream = info.upstream {
                    DialogHint(text: "上游：\(upstream)。如果推送被拒绝，本地提交不会丢失。先抓取并比较差异。")
                }
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "推送", disabled: remote.isEmpty || model.remotes.isEmpty) {
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.push(
                        remote: remote,
                        branch: branch.isEmpty ? model.info?.branch : branch,
                        remoteBranch: remoteBranch.trimmingCharacters(in: .whitespaces).isEmpty ? nil : remoteBranch,
                        setUpstream: setUpstream,
                        force: force,
                        tags: pushTags,
                        all: pushAll
                    )
                    if !ok { error = model.lastError }
                }
            }
        }
        .onAppear(perform: configure)
    }

    private func configure() {
        guard !initialized else { return }
        initialized = true
        let info = model.info
        branch = info?.branch ?? ""
        remoteBranch = info?.branch ?? ""
        if let upstream = info?.upstream, let slash = upstream.firstIndex(of: "/") {
            remote = String(upstream[..<slash])
            remoteBranch = String(upstream[upstream.index(after: slash)...])
        } else if let first = info?.remotes.first(where: { $0.name == "origin" }) ?? info?.remotes.first {
            remote = first.name
            setUpstream = info?.upstream == nil
        }
    }

    private var aheadCount: Int {
        guard let status = model.status, status.ahead > 0 else { return 0 }
        return status.ahead
    }
}

struct PullDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var remote = ""
    @State private var branch = ""
    @State private var strategy: PullStrategy = .ffOnly
    @State private var autostash = false
    @State private var error: String?
    @State private var initialized = false

    var body: some View {
        DialogWindow(title: "拉取", subtitle: "选择上游与整合策略", width: 560, height: 370) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    FormLabel(text: "当前分支")
                    Text(model.info?.branch ?? "—")
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                }
                HStack(spacing: 10) {
                    FormLabel(text: "远端")
                    Picker("", selection: $remote) {
                        ForEach(model.remotes) { item in
                            Text(item.name).tag(item.name)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
                FormTextField(label: "分支", text: $branch, placeholder: "上游分支", mono: true)
                HStack(spacing: 10) {
                    FormLabel(text: "整合策略")
                    Picker("", selection: $strategy) {
                        ForEach(PullStrategy.allCases, id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(maxWidth: .infinity)
                }
                DialogCheckbox(title: "拉取前自动贮藏本地更改", isOn: $autostash)
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                DialogHint(text: "仅快进会在需要合并时停止。默认不会自动强推或覆盖本地提交。")
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "拉取", disabled: remote.isEmpty) {
                error = nil
                model.lastError = nil
                Task {
                    await model.pull(
                        remote: remote,
                        branch: branch.trimmingCharacters(in: .whitespaces).isEmpty ? nil : branch,
                        strategy: strategy,
                        autostash: autostash
                    )
                    if model.status?.operation == nil, model.lastError != nil { error = model.lastError }
                }
            }
        }
        .onAppear(perform: configure)
    }

    private func configure() {
        guard !initialized else { return }
        initialized = true
        strategy = model.settings.pullStrategy
        if let upstream = model.info?.upstream, let slash = upstream.firstIndex(of: "/") {
            remote = String(upstream[..<slash])
            branch = String(upstream[upstream.index(after: slash)...])
        } else {
            remote = model.remotes.first(where: { $0.name == "origin" })?.name ?? model.remotes.first?.name ?? ""
        }
    }
}

struct FetchDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var allRemotes = true
    @State private var remote = ""
    @State private var prune = true
    @State private var tags = false
    @State private var initialized = false

    var body: some View {
        DialogWindow(title: "抓取", subtitle: "只更新共享的跟踪引用，不修改工作区", width: 520, height: 330) {
            VStack(alignment: .leading, spacing: 14) {
                DialogCheckbox(title: "抓取全部远端", isOn: $allRemotes)
                if !allRemotes {
                    HStack(spacing: 10) {
                        FormLabel(text: "远端")
                        Picker("", selection: $remote) {
                            ForEach(model.remotes) { item in
                                Text(item.name).tag(item.name)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }
                }
                DialogCheckbox(title: "清理远端已删除的分支引用", isOn: $prune)
                DialogCheckbox(title: "同时抓取标签", isOn: $tags)
                if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                DialogHint(text: "抓取不会变更当前分支或提交历史。完成后可查看远端分支与本地分支的差异。")
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "抓取", disabled: model.remotes.isEmpty) {
                model.lastError = nil
                Task {
                    await model.fetch(remote: allRemotes ? nil : remote, all: allRemotes, prune: prune, tags: tags)
                    if model.lastError == nil { model.closeDialog() }
                }
            }
        }
        .onAppear {
            if !initialized {
                initialized = true
                remote = model.remotes.first?.name ?? ""
            }
        }
    }
}

struct CreateBranchDialog: View {
    @EnvironmentObject private var model: AppModel
    var startPoint: String
    @State private var name = ""
    @State private var start = ""
    @State private var checkout = false
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "新建分支", subtitle: "从指定提交创建一个新分支", width: 540, height: 330) {
            VStack(alignment: .leading, spacing: 14) {
                FormTextField(label: "分支名", text: $name, placeholder: "feature/my-feature", mono: true)
                FormTextField(label: "起点", text: $start, placeholder: "HEAD 或提交哈希", mono: true)
                DialogCheckbox(title: "创建后立即检出", isOn: $checkout)
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                DialogHint(text: "分支名必须符合 Git 引用格式。若目标分支已被其他工作树占用，切换前会阻止操作。")
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "创建分支", disabled: name.trimmingCharacters(in: .whitespaces).isEmpty || start.isEmpty) {
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.createBranch(name: name, startPoint: start, checkout: checkout)
                    if ok {
                        if checkout { model.closeDialog() } else { model.closeDialog() }
                    } else {
                        error = model.lastError
                    }
                }
            }
        }
        .onAppear {
            start = startPoint.isEmpty ? (model.selectedCommitHash ?? "HEAD") : startPoint
        }
    }
}

struct CreateTagDialog: View {
    @EnvironmentObject private var model: AppModel
    var target: String
    @State private var name = ""
    @State private var commit = ""
    @State private var message = ""
    @State private var push = false
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "新建标签", subtitle: "为某个提交创建轻量或附注标签", width: 560, height: 390) {
            VStack(alignment: .leading, spacing: 14) {
                FormTextField(label: "标签名", text: $name, placeholder: "v1.0.0", mono: true)
                FormTextField(label: "目标提交", text: $commit, placeholder: "HEAD 或提交哈希", mono: true)
                HStack(alignment: .top, spacing: 10) {
                    FormLabel(text: "说明")
                    TextEditor(text: $message)
                        .font(.system(size: 12))
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .frame(height: 82)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                }
                DialogCheckbox(title: "创建后推送到远端", isOn: $push)
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "创建标签", disabled: name.trimmingCharacters(in: .whitespaces).isEmpty) {
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.createTag(name: name, target: commit, message: message, push: push)
                    if ok { model.closeDialog() } else { error = model.lastError }
                }
            }
        }
        .onAppear {
            commit = target.isEmpty ? (model.selectedCommitHash ?? "HEAD") : target
        }
    }
}

struct MergeDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var source = ""
    @State private var noFF = false
    @State private var squash = false
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "合并", subtitle: "将来源分支合并到当前分支", width: 540, height: 360) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    FormLabel(text: "当前分支")
                    Text(model.info?.branch ?? "—")
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appText)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                }
                HStack(spacing: 10) {
                    FormLabel(text: "来源分支")
                    Picker("", selection: $source) {
                        Text("选择分支").tag("")
                        ForEach(candidates) { branch in
                            Text(branch.name).tag(branch.name)
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
                DialogCheckbox(title: "始终创建合并提交（--no-ff）", isOn: $noFF)
                    .disabled(squash)
                DialogCheckbox(title: "压缩合并（--squash，不创建提交，保留暂存更改）", isOn: $squash)
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                DialogHint(text: "目标固定为当前工作树的分支。压缩合并只把更改放入暂存区，不移动 HEAD；需要再手动提交。发生冲突后可稍后在状态栏继续或中止。")
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "合并", disabled: source.isEmpty) {
                error = nil
                model.lastError = nil
                Task {
                    await model.merge(source: source, noFF: noFF, squash: squash)
                    if model.status?.operation == nil {
                        if model.lastError == nil { model.closeDialog() } else { error = model.lastError }
                    }
                }
            }
        }
        .onChange(of: squash) { _, value in
            if value { noFF = false }
        }
    }

    private var candidates: [BranchInfo] {
        model.branches.filter { $0.name != model.info?.branch && !$0.isRemote }
    }
}

struct StashDialog: View {
    @EnvironmentObject private var model: AppModel
    @State private var message = ""
    @State private var includeUntracked = true
    @State private var keepIndex = false
    @State private var error: String?

    var body: some View {
        DialogWindow(title: "贮藏更改", subtitle: "把当前工作区的更改暂存起来", width: 540, height: 300) {
            VStack(alignment: .leading, spacing: 14) {
                FormTextField(label: "说明", text: $message, placeholder: "可选，例如：WIP 登录页")
                DialogCheckbox(title: "包含未跟踪文件", isOn: $includeUntracked)
                DialogCheckbox(title: "保留暂存区更改（--keep-index）", isOn: $keepIndex)
                if let error { DialogErrorBanner(message: error) }
                else if let lastError = model.lastError { DialogErrorBanner(message: lastError) }
                DialogHint(text: "贮藏会从工作区移除更改并保存到仓库。之后可从“已贮藏”中应用或弹出。")
                Spacer()
            }
            .padding(18)
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "贮藏", disabled: model.allFilesCount == 0) {
                error = nil
                model.lastError = nil
                Task {
                    let ok = await model.stashPush(message: message, includeUntracked: includeUntracked, keepIndex: keepIndex)
                    if ok { model.closeDialog() } else { error = model.lastError }
                }
            }
        }
    }
}