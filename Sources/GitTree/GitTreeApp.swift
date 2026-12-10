import SwiftUI
import AppKit
import GitTreeCore

@main
struct GitTreeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1100, minHeight: 680)
                .preferredColorScheme(colorScheme)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1600, height: 1000)
        .commands {
            GitTreeCommands()
        }
    }

    private var colorScheme: ColorScheme? {
        switch model.settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var secondaryWindows: [SecondaryWindow] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            for window in NSApp.windows {
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isMovableByWindowBackground = false
                window.backgroundColor = NSColor(hex: 0xF5F5F7)
                window.minSize = NSSize(width: 1100, height: 680)
            }
        }
        if CommandLine.arguments.contains("--new-window") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.openSecondaryWindow(initialPath: nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            let visible = sender.windows.filter { $0.isVisible }
            if visible.isEmpty {
                openSecondaryWindow(initialPath: nil)
            } else {
                for window in visible {
                    window.makeKeyAndOrderFront(nil)
                }
            }
        }
        return true
    }

    func openSecondaryWindow(initialPath: String?) {
        let model = AppModel(isSecondaryWindow: true)
        model.persistsWindowFrame = false
        model.pendingOpenPath = initialPath
        let root = RootView().environmentObject(model)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "GitTree"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = false
        window.backgroundColor = NSColor(hex: 0x1B1B1D)
        window.minSize = NSSize(width: 1100, height: 680)
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 1400, height: 900))
        window.center()
        let entry = SecondaryWindow(model: model)
        entry.controller = NSWindowController(window: window)
        window.delegate = entry
        entry.owner = self
        secondaryWindows.append(entry)
        entry.controller?.showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        CommandRouter.shared.activate(model)
    }

    fileprivate func removeSecondaryWindow(_ entry: SecondaryWindow) {
        secondaryWindows.removeAll { $0 === entry }
    }
}

@MainActor
private final class SecondaryWindow: NSObject, NSWindowDelegate {
    let model: AppModel
    var controller: NSWindowController?
    weak var owner: AppDelegate?

    init(model: AppModel) {
        self.model = model
    }

    func windowWillClose(_ notification: Notification) {
        owner?.removeSecondaryWindow(self)
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    private var colorScheme: ColorScheme? {
        switch model.settings.theme {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    var body: some View {
        ZStack {
            if !model.ready {
                SplashView()
            } else if model.info != nil {
                WorkspaceView()
            } else {
                WelcomeView()
            }
        }
        .background(Color.appWindow)
        .background(WindowConfigurator(onActive: { CommandRouter.shared.activate(model) }, savesFrame: model.persistsWindowFrame))
        .preferredColorScheme(colorScheme)
        .ignoresSafeArea(.container, edges: .top)
        .onAppear { CommandRouter.shared.activate(model) }
        .task {
            await model.bootstrap()
            await applyDebugLaunchOptions()
            if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
                let path = CommandLine.arguments[index + 1]
                var delay: Double = 2.2
                if let delayIndex = CommandLine.arguments.firstIndex(of: "--snapshot-delay"), delayIndex + 1 < CommandLine.arguments.count {
                    delay = Double(CommandLine.arguments[delayIndex + 1]) ?? delay
                }
                try? await Task.sleep(nanoseconds: UInt64(max(0.2, delay) * 1_000_000_000))
                Snapshotter.captureMainWindow(to: path)
            }
        }
        .overlay(alignment: .bottom) {
            ToastOverlay()
        }
        .sheet(item: Binding(
            get: { model.dialog },
            set: { model.dialog = $0 }
        )) { dialog in
            DialogHostView(dialog: dialog)
                .environmentObject(model)
                .id(dialog.id)
        }
    }
}

struct SplashView: View {
    var body: some View {
        VStack(spacing: 14) {
            LogoMark(size: 64)
            Text("GitTree").font(.system(size: 26, weight: .semibold))
            Text("正在准备工作区…").font(AppFont.small).foregroundStyle(Color.appSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appWindow)
    }
}

struct LogoMark: View {
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x3B82F6), Color(hex: 0x7C5CFC)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.system(size: size * 0.52, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.12), radius: 3, y: 1)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }
}

struct GitTreeCommands: Commands {
    @ObservedObject private var router = CommandRouter.shared
    private var model: AppModel { router.model }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("关于 GitTree") { model.openDialog(.about) }
        }
        CommandGroup(replacing: .appSettings) {
            Button("设置…") { model.openDialog(.appSettings(.general)) }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(replacing: .newItem) {
            Button("新建窗口") {
                (NSApp.delegate as? AppDelegate)?.openSecondaryWindow(initialPath: model.worktree)
            }
            .keyboardShortcut("n", modifiers: .command)
            Divider()
            Button("打开仓库…") { chooseRepository() }
                .keyboardShortcut("o", modifiers: .command)
            Button("克隆仓库…") { model.openDialog(.clone) }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            Button("新建仓库…") { model.openDialog(.initialize) }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Divider()
            Button("关闭窗口") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: .command)
        }
        CommandMenu("仓库") {
            Button("提交…") { NotificationCenter.default.post(name: .gitTreeCommit, object: nil) }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.info == nil)
            Button("提交并推送…") { NotificationCenter.default.post(name: .gitTreeCommitAndPush, object: nil) }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(model.info == nil)
            Divider()
            Button("抓取") { model.openDialog(.fetch) }
                .keyboardShortcut("f", modifiers: [.command, .shift])
                .disabled(model.info == nil)
            Button("拉取…") { model.openDialog(.pull) }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(model.info == nil)
            Button("推送…") { model.openDialog(.push(commitCreated: false)) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(model.info == nil)
            Divider()
            Button("新建分支…") { model.openDialog(.createBranch(startPoint: model.selectedCommitHash ?? "HEAD")) }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(model.info == nil)
            Button("合并…") { model.openDialog(.merge) }
                .disabled(model.info == nil)
            Button("交互式变基…") {
                if let hash = model.selectedCommitHash {
                    model.openDialog(.interactiveRebase(commitHash: hash))
                }
            }
            .disabled(model.info == nil || model.selectedCommitHash == nil)
            Button("重置当前分支…") {
                if let hash = model.selectedCommitHash {
                    model.openDialog(.resetBranch(commitHash: hash))
                }
            }
            .disabled(model.info == nil || model.selectedCommitHash == nil)
            Button("贮藏…") { model.openDialog(.stash) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(model.info == nil)
            Divider()
            Button("本地分支…") { model.openDialog(.branches) }
                .disabled(model.info == nil)
            Button("标签…") { model.openDialog(.tags) }
                .disabled(model.info == nil)
            Button("远程仓库…") { model.openDialog(.remotes) }
                .disabled(model.info == nil)
            Button("管理工作树…") { model.openDialog(.worktrees) }
                .disabled(model.info == nil)
            Button("Bisect…") { model.openDialog(.bisect) }
                .disabled(model.info == nil)
            Button("Git Flow…") { model.openDialog(.gitFlow) }
                .disabled(model.info == nil)
            Button("Git LFS…") { model.openDialog(.lfs) }
                .disabled(model.info == nil)
            Button("Reflog…") { model.openDialog(.reflog) }
                .disabled(model.info == nil)
            Button("同步注释…") { model.openDialog(.noteSync) }
                .disabled(model.info == nil || model.remotes.isEmpty)
            Button("操作记录…") { model.openDialog(.operations) }
            Divider()
            Button("仓库设置…") { model.openDialog(.repoSettings(.remotes)) }
                .keyboardShortcut(",", modifiers: [.command, .option])
                .disabled(model.info == nil)
            Button("应用补丁…") { Task { await model.applyPatchFromFile() } }
                .disabled(model.info == nil)
            Button("导出工作区补丁…") { Task { await model.exportWorkingTreePatch() } }
                .disabled(model.info == nil)
            Button("导出 HEAD ZIP 归档…") { Task { await model.exportArchive(commit: "HEAD", format: .zip) } }
                .disabled(model.info == nil)
            Divider()
            Button("导出完整仓库备份…") { Task { await model.exportBundle() } }
                .disabled(model.info == nil)
            Button("验证仓库备份…") { Task { await model.verifyBundle() } }
                .disabled(model.info == nil)
            Button("从备份恢复…") { Task { await model.restoreBundle() } }
            Divider()
            Button("清理未跟踪文件…") { model.openDialog(.clean) }
                .disabled(model.info == nil)
            Divider()
            Button("在浏览器中打开仓库") {
                if let remote = model.remotes.first(where: { $0.name == "origin" }) ?? model.remotes.first,
                   let url = HostingIntegration.repositoryURL(remote.pushUrl ?? remote.url) {
                    model.openURL(url.absoluteString)
                }
            }
            .disabled(model.info == nil || model.remotes.isEmpty)
            Button("创建 Pull Request…") { model.openDialog(.pullRequest) }
                .disabled(model.info == nil || model.remotes.isEmpty)
            Button(model.isCurrentBookmarked ? "取消收藏当前仓库" : "收藏当前仓库") { model.toggleBookmark() }
                .disabled(model.info == nil)
            Divider()
            Button("在 Finder 中显示") { model.revealInFinder() }
                .disabled(model.info == nil)
            Button("在终端中打开") { model.openTerminal() }
                .disabled(model.info == nil)
        }
        CommandGroup(after: .sidebar) {
            Button(model.sidebarVisible ? "隐藏侧边栏" : "显示侧边栏") {
                model.sidebarVisible.toggle()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
            Button(model.commitPanelVisible ? "隐藏提交面板" : "显示提交面板") {
                model.commitPanelVisible.toggle()
            }
            .keyboardShortcut("c", modifiers: [.command, .control])
            Button(model.detailPanelVisible ? "隐藏详情面板" : "显示详情面板") {
                model.detailPanelVisible.toggle()
            }
            .keyboardShortcut("d", modifiers: [.command, .control])
            Divider()
            Button("聚焦提交说明") {
                model.commitPanelVisible = true
                NotificationCenter.default.post(name: .gitTreeFocusCommit, object: nil)
            }
            .keyboardShortcut("m", modifiers: [.command, .control])
            .disabled(model.info == nil)
            Button("聚焦搜索") {
                model.showCommitSearch()
            }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(model.info == nil)
            Button("在文件中搜索…") { model.openDialog(.fileSearch) }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(model.info == nil)
            Button("暂存全部更改") {
                Task { await model.stageAll() }
            }
            .keyboardShortcut("s", modifiers: [.command, .option])
            .disabled(model.info == nil)
            Button("取消暂存全部更改") {
                Task { await model.unstageAll() }
            }
            .keyboardShortcut("u", modifiers: [.command, .option])
            .disabled(model.info == nil)
            Divider()
            Button("命令面板…") { model.openDialog(.commandPalette) }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Button("刷新") {
                Task { await model.refreshAll() }
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model.info == nil)
            Divider()
            Button("下一个标签页") { model.selectNextTab() }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(!model.canCycleTabs)
            Button("上一个标签页") { model.selectPreviousTab() }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(!model.canCycleTabs)
            Button("关闭当前标签页") { model.closeCurrentTab() }
                .keyboardShortcut("w", modifiers: [.command, .shift])
                .disabled(!model.canCloseCurrentTab)
        }
        CommandGroup(replacing: .help) {
            Button("环境检查…") { model.openDialog(.environmentCheck) }
            Divider()
            Button("GitTree 帮助") { model.openDialog(.help) }
            Button("GitTree 项目主页") { model.openURL("https://github.com/Winter-Yang/GitTree") }
            Button("报告问题") { model.openURL("https://github.com/Winter-Yang/GitTree/issues") }
        }
    }

    private func chooseRepository() {
        if let path = model.selectDirectory(title: "打开 Git 仓库") {
            Task { _ = await model.openRepository(path: path) }
        }
    }
}

extension RootView {
    @MainActor
    private func applyDebugLaunchOptions() async {
        let args = CommandLine.arguments
        if args.contains("--all-branches") {
            await model.setLogFilters { $0.scope = "all" }
        }
        if args.contains("--dark") {
            var settings = model.settings
            settings.theme = .dark
            model.saveSettings(settings)
        }
        if args.contains("--light") {
            var settings = model.settings
            settings.theme = .light
            model.saveSettings(settings)
        }
        if let index = args.firstIndex(of: "--switch-worktree"), index + 1 < args.count {
            await model.switchWorktree(args[index + 1])
        }
        if args.contains("--workspace-changes") {
            model.workspaceSection = .changes
            model.mainView = .workingCopy
        }
        if args.contains("--diff-unified") {
            var settings = model.settings
            settings.diffMode = .unified
            model.saveSettings(settings)
        }
        if let index = args.firstIndex(of: "--diff-path"), index + 1 < args.count {
            await model.openDiff(path: args[index + 1], staged: false)
        }
        if args.contains("--workspace-history") {
            model.workspaceSection = .history
            model.mainView = .log
        }
        if args.contains("--workspace-search") {
            model.workspaceSection = .search
            model.mainView = .search
            model.focusSearchToken += 1
        }
        if let index = args.firstIndex(of: "--search-query"), index + 1 < args.count {
            await model.setLogFilters { $0.search = args[index + 1] }
            model.workspaceSection = .search
            model.mainView = .search
        }
        if let index = args.firstIndex(of: "--stage-all") {
            _ = index
            await model.stageAll()
        }
        if let index = args.firstIndex(of: "--file-history"), index + 1 < args.count {
            await model.showFileHistory(path: args[index + 1])
        }
        if let index = args.firstIndex(of: "--draft"), index + 1 < args.count {
            model.setDraft(args[index + 1])
        }
        if args.contains("--resolve-conflicts"), let paths = model.status?.conflictedFiles.map({ $0.path }), !paths.isEmpty {
            await model.resolveConflict(paths: paths, resolution: .theirs)
        }
        if args.contains("--continue-operation"), let operation = model.status?.operation {
            await model.continueOperation(operation)
        }
        if args.contains("--shelve-demo") {
            _ = await model.shelveChanges(title: "界面演示搁置", message: "验证 Shelf 工作流", includeUntracked: true)
        }
        if args.contains("--commit-demo") {
            await model.stageAll()
            let message = "原生界面冒烟测试\n\n由 GitTree UI 模型创建的提交。"
            model.setDraft(message)
            _ = await model.commit(message: message)
        }
        if let index = args.firstIndex(of: "--diff"), index + 1 < args.count {
            let path = args[index + 1]
            await model.openDiff(path: path, staged: false, untracked: false)
        }
        if args.contains("--line-stage-demo") {
            try? await Task.sleep(nanoseconds: 600_000_000)
            NotificationCenter.default.post(name: .gitTreeLineStageDemo, object: nil)
        }
        if args.contains("--line-stage-apply-demo") {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            NotificationCenter.default.post(name: .gitTreeLineStageApply, object: nil)
        }
        if let index = args.firstIndex(of: "--blame"), index + 1 < args.count {
            await model.openBlame(path: args[index + 1], revision: nil)
        }
        if args.contains("--multi-select-demo"), model.log.count >= 3 {
            await model.selectCommit(model.log[0].hash)
            await model.selectCommit(model.log[1].hash, command: true)
        }
        if args.contains("--rebase-reword-demo") {
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                NotificationCenter.default.post(name: .gitTreeRebaseRewordDemo, object: nil)
            }
        }
        if args.contains("--rebase-apply-demo") {
            Task {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                NotificationCenter.default.post(name: .gitTreeRebaseRewordDemo, object: nil)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                NotificationCenter.default.post(name: .gitTreeRebaseApplyDemo, object: nil)
            }
        }
        if let index = args.firstIndex(of: "--dialog"), index + 1 < args.count {
            switch args[index + 1] {
            case "push": model.openDialog(.push(commitCreated: false))
            case "pull": model.openDialog(.pull)
            case "fetch": model.openDialog(.fetch)
            case "clone": model.openDialog(.clone)
            case "init": model.openDialog(.initialize)
            case "branch": model.openDialog(.createBranch(startPoint: "HEAD"))
            case "tag": model.openDialog(.createTag(target: "HEAD"))
            case "merge": model.openDialog(.merge)
            case "stash": model.openDialog(.stash)
            case "branches": model.openDialog(.branches)
            case "tags": model.openDialog(.tags)
            case "remotes": model.openDialog(.remotes)
            case "stashes": model.openDialog(.stashes)
            case "worktrees": model.openDialog(.worktrees)
            case "add-worktree": model.openDialog(.addWorktree)
            case "submodules": model.openDialog(.submodules)
            case "add-submodule": model.openDialog(.addSubmodule)
            case "shelf-create": model.openDialog(.shelfCreate)
            case "shelf-detail":
                if let shelf = model.shelves.first { model.openDialog(.shelfDetail(shelf)) }
            case "rebase":
                if let hash = model.log.last?.hash { model.openDialog(.interactiveRebase(commitHash: hash)) }
            case "lfs": model.openDialog(.lfs)
            case "git-flow": model.openDialog(.gitFlow)
            case "bisect": model.openDialog(.bisect)
            case "file-search": model.openDialog(.fileSearch)
            case "pull-request": model.openDialog(.pullRequest)
            case "environment-check": model.openDialog(.environmentCheck)
            case "clean": model.openDialog(.clean)
            case "note-sync": model.openDialog(.noteSync)
            case "help": model.openDialog(.help)
            case "command-palette": model.openDialog(.commandPalette)
            case "reflog": model.openDialog(.reflog)
            case "reset":
                if let hash = (model.log.dropFirst().first ?? model.log.first)?.hash {
                    model.openDialog(.resetBranch(commitHash: hash))
                }
            case "compare":
                if model.log.count >= 3 {
                    model.openDialog(.compareCommits(base: model.log[2].hash, target: model.log[0].hash))
                }
            case "operations": model.openDialog(.operations)
            case "settings": model.openDialog(.appSettings(.general))
            case "settings-diff": model.openDialog(.appSettings(.diff))
            case "settings-git": model.openDialog(.appSettings(.git))
            case "updates": model.openDialog(.appSettings(.updates))
            case "accounts": model.openDialog(.appSettings(.accounts))
            case "browser": model.openDialog(.browser)
            case "repo-settings": model.openDialog(.repoSettings(.template))
            case "hooks": model.openDialog(.repoSettings(.hooks))
            case "shortcuts": model.openDialog(.shortcuts)
            case "about": model.openDialog(.about)
            case "conflict":
                if let operation = model.status?.operation { model.openDialog(.conflict(operation)) }
            default: break
            }
        }
    }
}

extension Notification.Name {
    static let gitTreeCommit = Notification.Name("GitTree.commit")
    static let gitTreeCommitAndPush = Notification.Name("GitTree.commitAndPush")
    static let gitTreeFocusSearch = Notification.Name("GitTree.focusSearch")
    static let gitTreeFocusCommit = Notification.Name("GitTree.focusCommit")
    static let gitTreeLineStageDemo = Notification.Name("GitTree.lineStageDemo")
    static let gitTreeLineStageApply = Notification.Name("GitTree.lineStageApply")
    static let gitTreeRebaseRewordDemo = Notification.Name("GitTree.rebaseRewordDemo")
    static let gitTreeRebaseApplyDemo = Notification.Name("GitTree.rebaseApplyDemo")
    static let gitTreeTasksChanged = Notification.Name("GitTree.tasksChanged")
    static let gitTreeSettingsChanged = Notification.Name("GitTree.settingsChanged")
    static let gitTreeCancelTask = Notification.Name("GitTree.cancelTask")
}