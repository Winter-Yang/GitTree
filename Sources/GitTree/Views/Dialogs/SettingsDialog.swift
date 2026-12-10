import SwiftUI
import AppKit
import GitTreeCore

struct AppSettingsDialog: View {
    @EnvironmentObject private var model: AppModel
    var initialPage: SettingsPage
    @State private var page: SettingsPage = .general
    @State private var draft = AppSettings()
    @State private var loaded = false
    @State private var gitDetection: GitInstallation?
    @State private var actionName = ""
    @State private var actionCommand = ""
    @State private var actionArgs = ""
    @State private var updateCheckState: UpdateCheck?
    @State private var checkingUpdate = false

    var body: some View {
        DialogWindow(title: "设置", subtitle: "应用偏好", width: 800, height: 620) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(SettingsPage.allCases, id: \.self) { item in
                        Button {
                            page = item
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: item.icon)
                                    .font(.system(size: 11.5))
                                    .frame(width: 18)
                                Text(item.title).font(.system(size: 11.5))
                                Spacer()
                            }
                            .foregroundStyle(page == item ? Color.appText : Color.appSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(page == item ? Color.appSelection : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(10)
                .frame(width: 158)
                .background(Color.appSubtle.opacity(0.55))

                Rectangle().fill(Color.appBorder).frame(width: 0.7)

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        settingsContent
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "保存") {
                model.saveSettings(draft)
                model.closeDialog()
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            draft = model.settings
            page = initialPage
            gitDetection = model.installation
        }
    }

    @ViewBuilder
    private var settingsContent: some View {
        switch page {
        case .general: generalPage
        case .accounts: accountsPage
        case .commit: commitPage
        case .diff: diffPage
        case .git: gitPage
        case .actions: actionsPage
        case .updates: updatesPage
        case .advanced: advancedPage
        }
    }

    private var generalPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSection(title: "身份") {
                Toggle("使用 GitTree 身份覆盖仓库作者", isOn: $draft.useAppIdentity)
                    .font(.system(size: 11.5))
                HStack(spacing: 10) {
                    SettingsField(label: "姓名", text: $draft.userName, placeholder: "你的名字")
                    SettingsField(label: "邮箱", text: $draft.userEmail, placeholder: "you@example.com")
                }
                .disabled(!draft.useAppIdentity)
                Text("默认不会写入 ~/.gitconfig。启用覆盖后，仅在 GitTree 发起的提交中使用此身份。")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.appTertiary)
            }

            SettingsSection(title: "外观") {
                SettingsRow(label: "主题") {
                    Picker("", selection: $draft.theme) {
                        ForEach(ThemePreference.allCases, id: \.self) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
                SettingsRow(label: "语言") {
                    Picker("", selection: $draft.language) {
                        Text("简体中文").tag("zh-CN")
                        Text("English").tag("en")
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
            }

            SettingsSection(title: "工作区") {
                HStack(spacing: 10) {
                    Text("默认项目目录").font(.system(size: 11.5)).frame(width: 110, alignment: .leading)
                    Text(draft.defaultProjectDir ?? "未设置")
                        .font(AppFont.monoSmall)
                        .foregroundStyle(Color.appSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("选择…") {
                        if let path = model.selectDirectory(title: "选择默认项目目录") { draft.defaultProjectDir = path }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                SettingsRow(label: "终端") {
                    Picker("", selection: $draft.terminal) {
                        Text("Terminal").tag("terminal")
                        Text("iTerm2").tag("iterm")
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
                Toggle("启动时恢复上次窗口与项目", isOn: $draft.restoreWindow)
                    .font(.system(size: 11.5))
            }
        }
    }

    private var accountsPage: some View {
        AccountsSettingsView(defaultAccounts: Binding(
            get: { draft.defaultAccounts ?? [:] },
            set: { draft.defaultAccounts = $0 }
        ))
    }
    private func chooseExternalTool(_ assign: @escaping (String) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            assign(url.path)
        }
    }

    private var commitPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSection(title: "提交说明") {
                SettingsRow(label: "摘要提醒长度") {
                    HStack(spacing: 6) {
                        Stepper(value: $draft.commitSummaryLimit, in: 40...120) {
                            Text("\(draft.commitSummaryLimit) 字符").font(.system(size: 11))
                        }
                        .frame(width: 150)
                    }
                }
                Toggle("提交说明拼写检查", isOn: $draft.spellCheck)
                    .font(.system(size: 11.5))
                DialogHint(text: "摘要提醒只提示，不阻止提交。提交模板由仓库设置或 Git 配置提供。")
            }
            SettingsSection(title: "提交行为") {
                Toggle("提交前检查作者身份", isOn: .constant(true))
                    .font(.system(size: 11.5))
                    .disabled(true)
                Toggle("提交并推送时先确认远端范围", isOn: .constant(true))
                    .font(.system(size: 11.5))
                    .disabled(true)
            }
        }
    }

    private var diffPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSection(title: "显示") {
                SettingsRow(label: "默认视图") {
                    Picker("", selection: $draft.diffMode) {
                        ForEach(DiffMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                }
                SettingsRow(label: "上下文行数") {
                    Stepper(value: $draft.contextLines, in: 0...20) {
                        Text("\(draft.contextLines) 行").font(.system(size: 11))
                    }
                    .frame(width: 140)
                }
                Toggle("忽略纯空白差异", isOn: $draft.ignoreWhitespace)
                    .font(.system(size: 11.5))
            }
            SettingsSection(title: "外部工具") {
                HStack(alignment: .bottom, spacing: 6) {
                    SettingsField(label: "外部 Diff", text: Binding(get: { draft.externalDiffTool ?? "" }, set: { draft.externalDiffTool = $0.isEmpty ? nil : $0 }), placeholder: "可选，例如 /Applications/Kaleidoscope.app")
                    Button("选择…") { chooseExternalTool { draft.externalDiffTool = $0 } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                HStack(alignment: .bottom, spacing: 6) {
                    SettingsField(label: "合并工具", text: Binding(get: { draft.mergeTool ?? "" }, set: { draft.mergeTool = $0.isEmpty ? nil : $0 }), placeholder: "可选")
                    Button("选择…") { chooseExternalTool { draft.mergeTool = $0 } }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                DialogHint(text: "外部 Diff 调用格式为 <工具> <旧文件> <新文件>；合并工具为 <工具> <base> <ours> <theirs>。工具不可用时会提示错误。")
            }
        }
    }

    private var gitPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSection(title: "Git 可执行文件") {
                HStack(spacing: 8) {
                    TextField("自动检测", text: Binding(get: { draft.gitPath ?? "" }, set: { draft.gitPath = $0.isEmpty ? nil : $0 }))
                        .textFieldStyle(.plain)
                        .font(AppFont.monoSmall)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                    Button("检测") {
                        gitDetection = GitRunner.shared.detect(explicitPath: draft.gitPath)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("选择…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url { draft.gitPath = url.path }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                if let detection = gitDetection {
                    HStack(spacing: 5) {
                        Image(systemName: detection.available ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(detection.available ? Color.appGreen : Color.appRed)
                        Text(detection.version ?? detection.error ?? "未检测到 Git")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appSecondary)
                    }
                }
            }
            SettingsSection(title: "SSH") {
                HStack(spacing: 8) {
                    TextField("系统 ssh 配置（留空）", text: Binding(
                        get: { draft.sshKeyPath ?? "" },
                        set: { draft.sshKeyPath = $0.isEmpty ? nil : $0 }
                    ))
                    .textFieldStyle(.plain)
                    .font(AppFont.monoSmall)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Color.appSubtle, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
                    Button("选择…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = false
                        if panel.runModal() == .OK, let url = panel.url { draft.sshKeyPath = url.path }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                DialogHint(text: "指定私钥后 Git 使用 ssh -i <key> -o IdentitiesOnly=yes；留空则使用系统 ~/.ssh/config。")
                Toggle("SSH 密码/口令交互提示", isOn: Binding(
                    get: { draft.sshAskPassEnabled ?? true },
                    set: { draft.sshAskPassEnabled = $0 }
                ))
                .font(.system(size: 11.5))
                DialogHint(text: "需要密码时通过原生对话框询问并只传给 ssh；不保存、不写日志。取消会让该次 Git 操作失败。未知主机密钥不会自动接受。")
            }
            SettingsSection(title: "拉取与后台行为") {
                SettingsRow(label: "默认拉取策略") {
                    Picker("", selection: $draft.pullStrategy) {
                        ForEach(PullStrategy.allCases, id: \.self) { strategy in
                            Text(strategy.title).tag(strategy)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
                Toggle("文件变动时自动刷新", isOn: $draft.autoRefresh)
                    .font(.system(size: 11.5))
                Toggle("打开仓库时抓取远端", isOn: $draft.fetchOnOpen)
                    .font(.system(size: 11.5))
                Toggle("后台自动抓取远端", isOn: $draft.backgroundFetch)
                    .font(.system(size: 11.5))
                if draft.backgroundFetch {
                    SettingsRow(label: "后台抓取间隔") {
                        Picker("", selection: $draft.backgroundFetchInterval) {
                            ForEach([1, 5, 10, 15, 30, 60], id: \.self) { minutes in
                                Text("\(minutes) 分钟").tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                }
                Toggle("允许写入全局 Git 配置", isOn: $draft.writeGlobalGitConfig)
                    .font(.system(size: 11.5))
                DialogHint(text: "关闭全局写入后，GitTree 的仓库设置不会修改 ~/.gitconfig。后台抓取默认关闭，可按 1–60 分钟间隔静默执行。")
            }
        }
    }

    private var actionsPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsSection(title: "自定义操作") {
                ForEach(draft.customActions) { action in
                    HStack(spacing: 8) {
                        Image(systemName: "terminal").font(.system(size: 10)).foregroundStyle(Color.appSecondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(action.name).font(.system(size: 11.5, weight: .medium))
                            Text("\(action.command) \(action.args)").font(AppFont.monoSmall).foregroundStyle(Color.appTertiary).lineLimit(1)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            draft.customActions.removeAll { $0.id == action.id }
                        } label: {
                            Image(systemName: "trash").font(.system(size: 10))
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("删除自定义操作 \(action.name)")
                    }
                    .padding(.vertical, 4)
                }
                if draft.customActions.isEmpty {
                    Text("还没有自定义操作。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                }
                HStack(spacing: 6) {
                    TextField("名称", text: $actionName).textFieldStyle(.roundedBorder).frame(width: 100)
                    TextField("可执行文件", text: $actionCommand).textFieldStyle(.roundedBorder).frame(width: 150)
                    TextField("参数", text: $actionArgs).textFieldStyle(.roundedBorder)
                    Button("添加") {
                        guard !actionName.isEmpty, !actionCommand.isEmpty else { return }
                        draft.customActions.append(CustomAction(name: actionName, command: actionCommand, args: actionArgs))
                        actionName = ""
                        actionCommand = ""
                        actionArgs = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                DialogHint(text: "参数按空格拆分，不支持 shell 展开。执行前会显示命令与目录，且不会读取项目文本中的命令。")
            }
        }
    }

    private var updatesPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSection(title: "更新") {
                SettingsRow(label: "更新通道") {
                    Picker("", selection: $draft.updateChannel) {
                        Text("稳定版").tag("stable")
                        Text("预览版").tag("beta")
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
                Toggle("启动时检查更新", isOn: $draft.checkUpdates)
                    .font(.system(size: 11.5))
                HStack(spacing: 8) {
                    Text("当前版本 \(currentVersion)")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.appSecondary)
                    Spacer()
                    Button(checkingUpdate ? "检查中…" : "检查更新") {
                        Task { await checkForUpdates() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(checkingUpdate)
                }
                if let updateCheckState {
                    updateStatusView(updateCheckState)
                }
                DialogHint(text: "检查、下载与安装相互独立。下载安装包后由 macOS 手动安装；当前构建不自动替换应用。")
            }
        }
    }

    private var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.10"
    }

    private func checkForUpdates() async {
        checkingUpdate = true
        updateCheckState = await UpdateService.check(currentVersion: currentVersion, channel: draft.updateChannel)
        checkingUpdate = false
    }

    @ViewBuilder
    private func updateStatusView(_ state: UpdateCheck) -> some View {
        switch state {
        case .upToDate(let current):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appGreen)
                Text("已是最新版本 v\(current)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
            }
        case .noReleases:
            HStack(spacing: 6) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appTertiary)
                Text("仓库还没有正式发布版本。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
            }
        case .failed(let message):
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appOrange)
                Text(message)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .available(let release):
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.appAccent)
                    Text("发现新版本 v\(release.version)")
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                }
                if !release.notes.isEmpty {
                    ScrollView {
                        Text(release.notes)
                            .font(.system(size: 10))
                            .foregroundStyle(Color.appSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 110)
                    .padding(8)
                    .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
                }
                HStack(spacing: 8) {
                    if let page = release.pageURL {
                        Button("打开发布页") { NSWorkspace.shared.open(page) }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    if let download = release.downloadURL {
                        Button("下载安装包") { NSWorkspace.shared.open(download) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                    Spacer()
                }
            }
            .padding(10)
            .background(Color.appSubtle.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.appBorder, lineWidth: 0.7))
        }
    }

    private var advancedPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            SettingsSection(title: "界面") {
                Toggle("显示在线头像", isOn: $draft.showAvatars)
                    .font(.system(size: 11.5))
                Toggle("窄窗口时折叠侧栏", isOn: .constant(false))
                    .font(.system(size: 11.5))
                    .disabled(true)
                SettingsRow(label: "日志详细度") {
                    Picker("", selection: $draft.timeFormat) {
                        Text("相对时间").tag("relative")
                        Text("绝对时间").tag("absolute")
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
            }
            SettingsSection(title: "诊断") {
                HStack(spacing: 8) {
                    Button("打开应用数据目录") { model.openStateFolder() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button("重新启动 GitTree") {
                        NSApp.terminate(nil)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                Button("重置所有应用偏好", role: .destructive) {
                    let alert = NSAlert()
                    alert.messageText = "重置所有应用偏好？"
                    alert.informativeText = "只重置界面与 GitTree 偏好，不会删除仓库、工作树、凭据或 Git 历史。"
                    alert.alertStyle = .warning
                    alert.addButton(withTitle: "重置")
                    alert.addButton(withTitle: "取消")
                    if alert.runModal() == .alertFirstButtonReturn {
                        draft = AppSettings()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}

struct SettingsSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.appSecondary)
            VStack(alignment: .leading, spacing: 9) {
                content()
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.appSubtle.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.appBorder.opacity(0.8), lineWidth: 0.7))
        }
    }
}

struct SettingsRow<Content: View>: View {
    var label: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(.system(size: 11.5))
                .frame(width: 140, alignment: .leading)
            content()
            Spacer()
        }
    }
}

struct SettingsField: View {
    var label: String
    @Binding var text: String
    var placeholder: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 10)).foregroundStyle(Color.appSecondary)
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.8))
        }
        .frame(maxWidth: .infinity)
    }
}

struct RepoSettingsDialog: View {
    @EnvironmentObject private var model: AppModel
    var initialPage: RepoSettingsPage
    @State private var page: RepoSettingsPage = .template
    @State private var config: RepoConfig?
    @State private var user = ""
    @State private var email = ""
    @State private var signingKey = ""
    @State private var signCommits = false
    @State private var pullStrategy: PullStrategy = .ffOnly
    @State private var configText = ""

    var body: some View {
        DialogWindow(title: "仓库设置", subtitle: model.info?.name ?? "当前仓库", width: 760, height: 580) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(RepoSettingsPage.allCases, id: \.self) { item in
                        Button {
                            page = item
                            loadConfig()
                        } label: {
                            HStack(spacing: 7) {
                                Text(item.title).font(.system(size: 11.5))
                                Spacer()
                            }
                            .foregroundStyle(page == item ? Color.appText : Color.appSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(page == item ? Color.appSelection : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(10)
                .frame(width: 150)
                .background(Color.appSubtle.opacity(0.55))
                Rectangle().fill(Color.appBorder).frame(width: 0.7)
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        repoContent
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } footer: {
            DialogSecondaryButton(title: "取消") { model.closeDialog() }
            DialogPrimaryButton(title: "保存") {
                Task {
                    if !user.trimmingCharacters(in: .whitespaces).isEmpty {
                        _ = await model.setLocalConfig("user.name", value: user)
                    }
                    if !email.trimmingCharacters(in: .whitespaces).isEmpty {
                        _ = await model.setLocalConfig("user.email", value: email)
                    }
                    _ = await model.setLocalConfig("commit.gpgsign", value: signCommits ? "true" : "false")
                    _ = await model.setLocalConfig("user.signingkey", value: signingKey.isEmpty ? nil : signingKey)
                    switch pullStrategy {
                    case .ffOnly:
                        _ = await model.setLocalConfig("pull.ff", value: "only")
                        _ = await model.setLocalConfig("pull.rebase", value: nil)
                    case .merge:
                        _ = await model.setLocalConfig("pull.ff", value: nil)
                        _ = await model.setLocalConfig("pull.rebase", value: "false")
                    case .rebase:
                        _ = await model.setLocalConfig("pull.ff", value: nil)
                        _ = await model.setLocalConfig("pull.rebase", value: "true")
                    }
                    await model.loadAll(history: false)
                    model.closeDialog()
                }
            }
        }
        .onAppear {
            page = initialPage
            loadConfig()
        }
    }

    @ViewBuilder
    private var repoContent: some View {
        switch page {
        case .template:
            SettingsSection(title: "提交模板") {
                Text("仓库提交模板来自 \(config?.path.configPath ?? "Git 配置") 中的 commit.template。");
                Text("当前模板：")
                Text(config?.commitTemplate?.isEmpty == false ? config!.commitTemplate! : "未设置")
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appSecondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
                DialogHint(text: "编辑模板文件后，新的空白提交说明会自动使用模板。已输入的草稿不会被覆盖。")
            }
            SettingsSection(title: "路径") {
                Text(config?.path.configPath ?? "—")
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appSecondary)
                    .textSelection(.enabled)
            }
        case .remotes:
            SettingsSection(title: "远程仓库") {
                ForEach(model.remotes) { remote in
                    HStack(spacing: 8) {
                        Image(systemName: "network").font(.system(size: 10)).foregroundStyle(Color.appAccent)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(remote.name).font(.system(size: 11.5, weight: .medium))
                            Text(remote.url).font(AppFont.monoSmall).foregroundStyle(Color.appTertiary).lineLimit(1)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 3)
                }
                if model.remotes.isEmpty {
                    Text("没有配置远端").font(.system(size: 10.5)).foregroundStyle(Color.appTertiary)
                }
                Button("编辑远程仓库…") { model.openDialog(.remotes) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        case .security:
            SettingsSection(title: "提交签名") {
                Toggle("使用 GPG/SSH 签名提交", isOn: $signCommits)
                    .font(.system(size: 11.5))
                SettingsField(label: "签名密钥 ID", text: $signingKey, placeholder: "GPG key id 或 SSH key 路径")
                DialogHint(text: "GitTree 不保存私钥。签名由 Git 与 GPG/SSH Agent 完成；失败时会保留提交草稿并显示脱敏输出。")
            }
            SettingsSection(title: "保护分支提示") {
                Text("推送前确认由工具栏的推送对话框负责。服务器端保护规则仍以远端为准，客户端提示不能替代服务器权限。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.appSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .advanced:
            SettingsSection(title: "作者覆盖") {
                HStack(spacing: 10) {
                    SettingsField(label: "姓名", text: $user)
                    SettingsField(label: "邮箱", text: $email)
                }
                DialogHint(text: "这些值写入仓库本地配置，只影响当前仓库。留空表示继承 Git 配置。")
            }
            SettingsSection(title: "拉取策略") {
                Picker("", selection: $pullStrategy) {
                    ForEach(PullStrategy.allCases, id: \.self) { item in
                        Text(item.title).tag(item)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 260)
                DialogHint(text: "仓库覆盖优先于 App 默认值。切换不会重写已存在的工作区更改。")
            }
            SettingsSection(title: "配置作用域") {
                Text("仓库配置：\(config?.path.configPath ?? "")")
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appTertiary)
                    .textSelection(.enabled)
            }
        case .hooks:
            SettingsSection(title: "Git Hooks") {
                HStack(spacing: 8) {
                    Text("仓库 Hooks 目录")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.appSecondary)
                    Spacer()
                    Button("打开目录") { model.openHooksDirectory() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    Button {
                        Task { await model.loadHooks() }
                    } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 10))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityLabel("刷新 Hooks")
                }
                if model.hooks.isEmpty {
                    Text("还没有 Hook。可从右侧示例创建，或把脚本放入 Hooks 目录。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.appTertiary)
                        .padding(.vertical, 4)
                } else {
                    ForEach(model.hooks) { hook in
                        HStack(spacing: 8) {
                            Image(systemName: hook.executable ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 10))
                                .foregroundStyle(hook.executable ? Color.appGreen : Color.appTertiary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(hook.name)
                                    .font(AppFont.monoSmall)
                                    .foregroundStyle(Color.appText)
                                Text(hook.executable ? "已启用（可执行）" : "已存在但不可执行")
                                    .font(.system(size: 9))
                                    .foregroundStyle(Color.appTertiary)
                            }
                            Spacer()
                            Toggle("可执行", isOn: Binding(
                                get: { hook.executable },
                                set: { value in Task { await model.setHookExecutable(hook.name, enabled: value) } }
                            ))
                            .toggleStyle(.checkbox)
                            .font(.system(size: 9.5))
                            Button("打开") { NSWorkspace.shared.open(URL(fileURLWithPath: hook.path)) }
                                .buttonStyle(.borderless)
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.appSecondary)
                        }
                        .padding(.vertical, 4)
                        Divider()
                    }
                }
                HStack(spacing: 6) {
                    Text("从示例创建：")
                        .font(.system(size: 10))
                        .foregroundStyle(Color.appSecondary)
                    ForEach(["pre-commit", "commit-msg", "pre-push"], id: \.self) { name in
                        Button(name) { Task { await model.installHookSample(name) } }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(model.hooks.contains { $0.name == name })
                    }
                    Spacer()
                }
                DialogHint(text: "Hook 脚本会在对应 Git 操作时执行，具有当前用户权限。启用前请确认内容可信；GitTree 只管理可执行位，不修改脚本内容。")
            }
        case .config:
            SettingsSection(title: "配置文件") {
                Text(config?.path.configPath ?? "")
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appSecondary)
                    .textSelection(.enabled)
                Button("用默认应用打开") {
                    if let path = config?.path.configPath {
                        NSWorkspace.shared.open(URL(fileURLWithPath: path))
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Text(configText.isEmpty ? "无法读取配置文件" : configText)
                    .font(AppFont.monoSmall)
                    .foregroundStyle(Color.appSecondary)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.appPanel, in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBorder, lineWidth: 0.7))
                    .textSelection(.enabled)
                DialogHint(text: "外部修改配置文件后，重新打开仓库设置再比较。GitTree 不会覆盖未修改的键。")
            }
        }
    }

    private func loadConfig() {
        Task {
            await model.loadHooks()
            guard let loaded = await model.loadRepoConfig() else { return }
            config = loaded
            user = loaded.user.name ?? ""
            email = loaded.user.email ?? ""
            let entries = loaded.local
            signCommits = entries.last(where: { $0.key == "commit.gpgsign" })?.value == "true"
            signingKey = entries.last(where: { $0.key == "user.signingkey" })?.value ?? ""
            let rebase = entries.last(where: { $0.key == "pull.rebase" })?.value
            let ff = entries.last(where: { $0.key == "pull.ff" })?.value
            if rebase == "true" { pullStrategy = .rebase }
            else if ff == "only" { pullStrategy = .ffOnly }
            else if rebase == "false" { pullStrategy = .merge }
            if let path = try? String(contentsOfFile: loaded.path.configPath, encoding: .utf8) {
                configText = path
            }
        }
    }
}