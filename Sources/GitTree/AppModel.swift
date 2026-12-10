import Foundation
import AppKit
import Combine
import GitTreeCore

enum RetryPlan {
    case fetch(remote: String?, all: Bool, prune: Bool, tags: Bool)
    case pull(remote: String?, branch: String?, strategy: PullStrategy, autostash: Bool)
    case push(remote: String?, branch: String?, remoteBranch: String?, setUpstream: Bool, force: Bool, tags: Bool, all: Bool)
    case submoduleUpdate(initialize: Bool, remote: Bool)
    case submoduleSync
    case stashApply(StashEntry, pop: Bool, restoreIndex: Bool)
    case shelfApply(ShelfRecord, pop: Bool)
    case lfsPull
    case lfsFetch
    case lfsPrune
    case clone(url: String, directory: String, recursive: Bool)
    case customAction(CustomAction)
}

@MainActor
final class AppModel: ObservableObject {
    @Published var ready = false
    @Published var installation: GitInstallation
    @Published var settings: AppSettings
    @Published var bookmarks: [Bookmark]
    @Published var bookmarkGroups: [BookmarkGroup]
    @Published var recent: [RecentProject]
    @Published var repos: [RepoInfo] = []
    @Published var activeRepoID: String?
    @Published var info: RepoInfo?
    @Published var worktree: String?
    @Published var status: RepoStatus?
    @Published var statuses: [String: RepoStatus] = [:]
    @Published var branches: [BranchInfo] = []
    @Published var tags: [TagInfo] = []
    @Published var stashes: [StashEntry] = []
    @Published var reflogEntries: [ReflogEntry] = []
    @Published var reflogLoading = false
    @Published var lfsStatus: LFSStatus?
    @Published var lfsLocks: [LFSLock] = []
    @Published var lfsLockError: String?
    @Published var lfsLoading = false
    @Published var gitFlowStatus: GitFlowStatus?
    @Published var hooks: [HookInfo] = []
    @Published var bisectStatus: BisectStatus?
    @Published var bisectStepsLeft: Int?
    @Published var remotes: [RemoteInfo] = []
    @Published var submodules: [SubmoduleInfo] = []
    @Published var shelves: [ShelfRecord] = []
    @Published var recentCommitMessages: [String] = []
    @Published var accounts: [CredentialAccount] = []
    @Published var commitPanelTab: CommitPanelTab = .commit
    @Published var log: [CommitSummary] = []
    @Published var graph = GraphLayout(rows: [], laneCount: 1)
    @Published var logHasMore = false
    @Published var logLoading = false
    @Published var logFilters = LogFilters()
    @Published var selectedCommitHash: String?
    @Published var selectedCommitHashes: Set<String> = []
    @Published var selectionAnchor: String?
    @Published var selectedCommit: CommitDetail?
    @Published var selectedCommitNote: String?
    @Published var selectedPath: String?
    @Published var detailLoading = false
    @Published var diffTabs: [DiffTab] = []
    @Published var blameTabs: [BlameTab] = []
    @Published var mainView: MainViewKind = .log
    @Published var tasks: [OperationTask] = []
    @Published var dialog: DialogState?
    @Published var toasts: [ToastMessage] = []
    @Published var drafts: [String: String]
    @Published var sidebarVisible = true
    @Published var commitPanelVisible = true
    @Published var detailPanelVisible = true
    @Published var sidebarWidth: CGFloat = AppMetrics.sidebarWidth
    @Published var commitPanelWidth: CGFloat = AppMetrics.commitPanelWidth
    @Published var detailPanelWidth: CGFloat = AppMetrics.detailPanelWidth
    @Published var repoLoading = false
    @Published var switchingWorktreePath: String?
    @Published var workspaceSection: WorkspaceSection = .history
    @Published var focusSearchToken = 0
    @Published var cloneProgress: CloneProgress?
    @Published var cloneInProgress = false
    @Published var lastFetchAt: Date?
    @Published var backgroundFetchStatus: String?
    @Published var backgroundFetchInFlight = false
    private var cloneControl: CloneControl?
    @Published var lastError: String?
    @Published var showOperationArrow = false
    var autoRefreshEnabled: Bool { settings.autoRefresh }

    private var repositories: [String: GitRepository] = [:]
    private var refreshTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?
    private var repositoryWatcher: RepositoryWatcher?
    private var watchedSignature = ""
    private var watcherRefreshInFlight = false
    private var cancellations: [String: OperationCancellation] = [:]
    private var toastTasks: [UUID: Task<Void, Never>] = [:]
    private var lastAutoRefresh = Date.distantPast
    private var isRefreshing = false
    private var backgroundFetchTask: Task<Void, Never>?
    var persistsWindowFrame = true
    var isSecondaryWindow = false
    var pendingOpenPath: String?
    private var sharedObservers: [NSObjectProtocol] = []
    private var templateAppliedWorktrees: Set<String> = []
    private var didCheckLaunchUpdates = false
    @Published private var retryPlans: [String: RetryPlan] = [:]

    init(isSecondaryWindow: Bool = false) {
        self.isSecondaryWindow = isSecondaryWindow
        let state = StateStore.shared.state
        settings = state.settings
        bookmarks = state.bookmarks
        bookmarkGroups = state.bookmarkGroups
        recent = state.recent
        accounts = state.accounts
        drafts = state.drafts
        recentCommitMessages = state.recentCommitMessages
        tasks = state.operationLog.map { task in
            guard !isSecondaryWindow else { return task }
            var copy = task
            if copy.state == .running || copy.state == .queued {
                copy.state = .cancelled
                copy.error = "应用已重启，操作被中断"
            }
            return copy
        }
        GitRunner.shared.setConfiguredPath(state.settings.gitPath)
        GitRunner.shared.setSSHKeyPath(state.settings.sshKeyPath)
        GitRunner.shared.setSSHAskPassEnabled(state.settings.sshAskPassEnabled ?? true)
        installation = GitRunner.shared.detect()
        applyAppearance()
        installSharedObservers()
    }

    deinit {
        sharedObservers.forEach { NotificationCenter.default.removeObserver($0) }
        refreshTask?.cancel()
        detailTask?.cancel()
        backgroundFetchTask?.cancel()
        repositoryWatcher?.stop()
    }

    private func installSharedObservers() {
        sharedObservers.append(NotificationCenter.default.addObserver(forName: .gitTreeTasksChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSharedTasks() }
        })
        sharedObservers.append(NotificationCenter.default.addObserver(forName: .gitTreeSettingsChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refreshSharedSettings() }
        })
        sharedObservers.append(NotificationCenter.default.addObserver(forName: .gitTreeCancelTask, object: nil, queue: .main) { [weak self] notification in
            guard let taskID = notification.userInfo?["taskID"] as? String else { return }
            Task { @MainActor in
                if let cancellation = self?.cancellations[taskID] {
                    cancellation.cancel()
                } else if self?.tasks.first(where: { $0.id == taskID })?.kind == "clone" {
                    self?.cloneControl?.cancel()
                }
            }
        })
    }

    func refreshSharedState() {
        let state = StateStore.shared.state
        bookmarks = state.bookmarks
        bookmarkGroups = state.bookmarkGroups
        recent = state.recent
        accounts = state.accounts
        shelves = state.shelves
        recentCommitMessages = state.recentCommitMessages
        for (path, value) in state.drafts where drafts[path] == nil {
            drafts[path] = value
        }
        refreshSharedSettings()
        refreshSharedTasks()
    }

    private func refreshSharedSettings() {
        let updated = StateStore.shared.state.settings
        if updated.theme != settings.theme {
            settings = updated
            applyAppearance()
        } else {
            settings = updated
        }
    }

    private func refreshSharedTasks() {
        tasks = Self.mergeTasks(StateStore.shared.state.operationLog, tasks)
    }

    private static func mergeTasks(_ shared: [OperationTask], _ local: [OperationTask]) -> [OperationTask] {
        var map: [String: OperationTask] = [:]
        for task in shared { map[task.id] = task }
        for task in local { map[task.id] = task }
        return Array(map.values)
            .sorted { ($0.startedAt ?? .distantPast) > ($1.startedAt ?? .distantPast) }
            .prefix(200)
            .map { $0 }
    }

    // MARK: - Bootstrap

    func bootstrap() async {
        guard !ready else { return }
        if !installation.available {
            showToast(.error, installation.error ?? "未找到 Git")
        }
        bookmarks = bookmarks.map { bookmark in
            var copy = bookmark
            copy.missing = !FileManager.default.fileExists(atPath: bookmark.path)
            return copy
        }
        let arguments = CommandLine.arguments
        var commandLinePath: String?
        if let index = arguments.firstIndex(of: "--open"), index + 1 < arguments.count {
            commandLinePath = arguments[index + 1]
        }
        let initialPath = pendingOpenPath ?? commandLinePath
        var paths: [String] = []
        if let initialPath {
            paths = [initialPath]
        } else {
            let stored = StateStore.shared.state.openProjects
            for path in stored where !paths.contains(path) {
                paths.append(path)
            }
        }
        var opened: [RepoInfo] = []
        for path in paths.prefix(10) {
            do {
                let result = try await GitRepository.open(path: path)
                repositories[result.repository.worktree] = result.repository
                opened.append(result.info)
            } catch {
                // Stale project entries are ignored; they stay in recent/bookmarks.
            }
        }
        if !opened.isEmpty {
            repos = opened
            let preferred = initialPath ?? StateStore.shared.state.activeProject
            let target = opened.first(where: { $0.openPath == preferred || $0.root == preferred }) ?? opened[0]
            await activate(info: target, resetUI: true)
            if let initialPath, info?.worktrees.contains(where: { $0.path == initialPath }) == true {
                await switchWorktree(initialPath)
            }
        }
        ready = true
        applyAppearance()
        startAutoRefresh()
        if settings.checkUpdates {
            Task { await checkUpdatesAtLaunch() }
        }
    }

    private func checkUpdatesAtLaunch() async {
        guard !didCheckLaunchUpdates else { return }
        didCheckLaunchUpdates = true
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.10"
        let result = await UpdateService.check(currentVersion: version, channel: settings.updateChannel)
        if case .available(let release) = result {
            showToast(.info, "发现新版本 v\(release.version)，可在设置 → 更新中查看")
        }
    }

    private func startAutoRefresh() {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self else { return }
                if self.settings.autoRefresh,
                   NSApp.isActive,
                   !self.repoLoading,
                   Date().timeIntervalSince(self.lastAutoRefresh) > 3 {
                    await self.refreshStatus(quiet: true)
                }
            }
        }
    }

    // MARK: - Opening repositories

    func openRepository(path: String, activate activateRepo: Bool = true) async -> Bool {
        repoLoading = true
        defer { repoLoading = false }
        do {
            let (repository, repoInfo) = try await GitRepository.open(path: path)
            repositories[repository.worktree] = repository
            upsertRepo(repoInfo)
            if activateRepo {
                await activate(info: repoInfo, resetUI: true)
            }
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    private func activate(info rawInfo: RepoInfo, resetUI: Bool) async {
        let newInfo = applyWorktreeAliases(rawInfo)
        info = newInfo
        activeRepoID = newInfo.id
        worktree = newInfo.openPath
        startWatcher(newInfo)
        if resetUI {
            selectedCommitHash = nil
            selectedCommitHashes = []
            selectionAnchor = nil
            selectedCommit = nil
            selectedPath = nil
            diffTabs = []
            blameTabs = []
            commitPanelTab = .commit
            mainView = .log
            log = []
            graph = GraphLayout(rows: [], laneCount: 1)
            status = nil
            reflogEntries = []
            lfsStatus = nil
            lfsLocks = []
            lfsLockError = nil
            gitFlowStatus = nil
            hooks = []
            bisectStatus = nil
            bisectStepsLeft = nil
        }
        saveOpenProjects()
        touchRecent(newInfo)
        lastFetchAt = nil
        backgroundFetchStatus = nil
        await loadAll(history: true)
        await applyCommitTemplateIfNeeded(worktree: newInfo.openPath)
        startBackgroundFetching()
        triggerFetchOnOpenIfNeeded()
        Task { await self.loadLFSStatus() }
        Task { await self.loadGitFlowStatus() }
        Task { await self.loadBisectStatus() }
    }

    func switchWorktree(_ path: String) async {
        guard path != worktree else { return }
        switchingWorktreePath = path
        defer { switchingWorktreePath = nil }
        do {
            let (repository, rawInfo) = try await GitRepository.open(path: path)
            let repoInfo = applyWorktreeAliases(rawInfo)
            repositories[repository.worktree] = repository
            upsertRepo(repoInfo)
            info = repoInfo
            activeRepoID = repoInfo.id
            worktree = repoInfo.openPath
            startWatcher(repoInfo)
            selectedCommitHash = nil
            selectedCommitHashes = []
            selectionAnchor = nil
            selectedCommit = nil
            selectedCommitNote = nil
            selectedPath = nil
            diffTabs = []
            blameTabs = []
            commitPanelTab = .commit
            switch workspaceSection {
            case .changes: mainView = .workingCopy
            case .history: mainView = .log
            case .search: mainView = .search
            }
            log = []
            graph = GraphLayout(rows: [], laneCount: 1)
            logLoading = true
            status = statuses[repoInfo.openPath]
            reflogEntries = []
            lfsStatus = nil
            lfsLocks = []
            lfsLockError = nil
            gitFlowStatus = nil
            hooks = []
            bisectStatus = nil
            bisectStepsLeft = nil
            saveOpenProjects()
            backgroundFetchStatus = nil

            // The resource lists (branches/tags/remotes/submodules) are shared
            // by all worktrees of the same repository. Only the worktree
            // state and history need a round trip here, so switching does not
            // block on unrelated git commands or a full-screen loading mask.
            await loadWorktreeContent(path: repoInfo.openPath, repository: repository)
            guard worktree == repoInfo.openPath else { return }
            await applyCommitTemplateIfNeeded(worktree: repoInfo.openPath)
            guard worktree == repoInfo.openPath else { return }
            startBackgroundFetching()
            Task { await self.loadLFSStatus() }
            Task { await self.loadGitFlowStatus() }
            Task { await self.loadBisectStatus() }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    private func loadWorktreeContent(path: String, repository: GitRepository) async {
        do {
            let newStatus = try await repository.status()
            guard worktree == path else { return }
            status = newStatus
            statuses[path] = newStatus
        } catch {
            guard worktree == path else { return }
            showToast(.error, errorMessage(error))
        }
        guard worktree == path else { return }
        await loadLog(reset: true)
        guard worktree == path else { return }
        Task { await self.loadOtherWorktreeStatuses(except: path) }
    }

    /// Activates a worktree and optionally focuses one of its workspace views.
    /// This is the single entry point used by the sidebar, so switching and
    /// the follow-up action never race each other.
    func activateWorkspace(path: String? = nil, section: WorkspaceSection? = nil) async {
        if let path, path != worktree {
            await switchWorktree(path)
        }
        guard let section else { return }
        workspaceSection = section
        switch section {
        case .changes:
            commitPanelVisible = true
            commitPanelTab = .commit
            mainView = .workingCopy
        case .history:
            showLog()
        case .search:
            workspaceSection = .search
            mainView = .search
            focusSearchToken += 1
        }
    }

    func showCommitSearch() {
        workspaceSection = .search
        mainView = .search
        focusSearchToken += 1
    }

    func selectRepo(id: String) async {
        guard let repo = repos.first(where: { $0.id == id }) else { return }
        await switchWorktree(repo.openPath)
    }

    private func applyWorktreeAliases(_ info: RepoInfo) -> RepoInfo {
        var copy = info
        let aliases = StateStore.shared.state.worktreeAliases
        for index in copy.worktrees.indices {
            if let alias = aliases[copy.worktrees[index].path], !alias.isEmpty {
                copy.worktrees[index].displayName = alias
            }
        }
        return copy
    }

    private func upsertRepo(_ repoInfo: RepoInfo) {
        if let index = repos.firstIndex(where: { $0.id == repoInfo.id }) {
            repos[index] = repoInfo
        } else {
            repos.append(repoInfo)
        }
    }

    private func saveOpenProjects() {
        let paths = repos.map { $0.openPath }
        StateStore.shared.mutate { state in
            state.openProjects = Array(paths.prefix(12))
            state.activeProject = self.worktree
        }
    }

    private func touchRecent(_ repoInfo: RepoInfo) {
        var list = recent.filter { $0.path != repoInfo.openPath }
        list.insert(RecentProject(path: repoInfo.openPath, name: repoInfo.name), at: 0)
        recent = Array(list.prefix(20))
        StateStore.shared.mutate { state in
            state.recent = self.recent
        }
    }

    func repository(for path: String) async -> GitRepository? {
        if let cached = repositories[path] { return cached }
        do {
            let (repository, _) = try await GitRepository.open(path: path)
            repositories[repository.worktree] = repository
            return repository
        } catch {
            return nil
        }
    }

    func detectGit() {
        GitRunner.shared.setConfiguredPath(settings.gitPath)
        installation = GitRunner.shared.detect()
    }

    // MARK: - Loading

    func loadAll(history: Bool = true) async {
        guard let currentWorktree = worktree else { return }
        guard let repository = await repository(for: currentWorktree) else { return }
        do {
            let newInfo = applyWorktreeAliases(try await repository.loadInfo())
            info = newInfo
            upsertRepo(newInfo)
            startWatcher(newInfo)
            let newStatus = try await repository.status()
            status = newStatus
            statuses[currentWorktree] = newStatus
            async let branchList = repository.branches()
            async let tagList = repository.tags()
            async let stashList = repository.stashes()
            async let remoteList = repository.readRemotes()
            async let submoduleList = repository.submodules()
            let (b, t, s, r, sm) = try await (branchList, tagList, stashList, remoteList, submoduleList)
            branches = b
            tags = t
            stashes = s
            remotes = r
            submodules = sm
            shelves = StateStore.shared.state.shelves.filter { $0.repoID == newInfo.id }
            if history {
                await loadLog(reset: true)
            }
            Task { await self.loadOtherWorktreeStatuses(except: currentWorktree) }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func refreshStatus(quiet: Bool = false) async {
        guard let currentWorktree = worktree, !isRefreshing else { return }
        guard let repository = await repository(for: currentWorktree) else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            lastAutoRefresh = Date()
        }
        do {
            let newStatus = try await repository.status()
            status = newStatus
            statuses[currentWorktree] = newStatus
        } catch {
            if !quiet { showToast(.error, errorMessage(error)) }
        }
    }

    func refreshAll() async {
        guard !repoLoading else { return }
        if let currentWorktree = worktree, let repository = await repository(for: currentWorktree) {
            do {
                let newInfo = try await repository.loadInfo()
                info = newInfo
                upsertRepo(newInfo)
            } catch {
                showToast(.error, errorMessage(error))
            }
        }
        await loadAll(history: true)
    }

    // MARK: - File system watching

    private func startWatcher(_ info: RepoInfo) {
        let paths = [info.commonDir] + info.worktrees
            .filter { !$0.prunable && FileManager.default.fileExists(atPath: $0.path) }
            .map { $0.path }
        let signature = paths.sorted().joined(separator: "|")
        guard signature != watchedSignature else { return }
        repositoryWatcher?.stop()
        repositoryWatcher = nil
        watchedSignature = signature
        guard !paths.isEmpty else { return }
        let watcher = RepositoryWatcher(paths: paths) { [weak self] change in
            Task { @MainActor [weak self] in
                self?.handleFileSystemChange(change)
            }
        }
        watcher.start()
        repositoryWatcher = watcher
    }

    private func handleFileSystemChange(_ change: FileSystemChange) {
        guard !watcherRefreshInFlight else { return }
        watcherRefreshInFlight = true
        Task { [weak self] in
            guard let self else { return }
            if change.refsChanged {
                await self.refreshAll()
            } else {
                await self.refreshStatus(quiet: true)
            }
            if change.worktreeChanged || change.indexChanged {
                for blame in self.blameTabs where !blame.loading {
                    await self.loadBlame(id: blame.id)
                }
            }
            if change.worktreeChanged || change.indexChanged,
               case .diff(let id) = self.mainView,
               let tab = self.diffTabs.first(where: { $0.id == id }),
               tab.options.commit == nil {
                await self.loadDiff(id: id)
            }
            self.watcherRefreshInFlight = false
        }
    }

    private func loadOtherWorktreeStatuses(except current: String) async {
        guard let currentInfo = info else { return }
        for worktree in currentInfo.worktrees where worktree.path != current && !worktree.prunable && statuses[worktree.path] == nil {
            guard let repository = await repository(for: worktree.path) else { continue }
            if let newStatus = try? await repository.status() {
                statuses[worktree.path] = newStatus
            }
        }
    }

    // MARK: - Log

    func loadLog(reset: Bool = true) async {
        guard let currentWorktree = worktree else { return }
        guard let repository = await repository(for: currentWorktree) else { return }
        let skip = reset ? 0 : log.count
        if reset { logLoading = true }
        defer { logLoading = false }
        let query = LogQuery(
            worktree: currentWorktree,
            scope: logFilters.scope,
            limit: 250,
            skip: skip,
            search: logFilters.search.isEmpty ? nil : logFilters.search,
            author: logFilters.author.isEmpty ? nil : logFilters.author,
            since: logFilters.date.since,
            path: logFilters.path.isEmpty ? nil : logFilters.path
        )
        do {
            let page = try await repository.log(query)
            let newLog = reset ? page.commits : log + page.commits
            log = newLog
            logHasMore = page.hasMore
            graph = GraphLayoutBuilder.build(commits: newLog)
            if reset {
                selectedCommitHashes.formIntersection(Set(newLog.map { $0.hash }))
                if let selectedCommitHash, selectedCommitHashes.contains(selectedCommitHash) {
                    if selectedCommit == nil { await selectCommit(selectedCommitHash) }
                } else if let first = newLog.first {
                    await selectCommit(first.hash)
                } else {
                    selectedCommitHash = nil
                    selectedCommitHashes = []
                    selectionAnchor = nil
                    selectedCommit = nil
                    selectedPath = nil
                }
            }
        } catch {
            logLoading = false
            if !quietLogError(error) { showToast(.error, errorMessage(error)) }
        }
    }

    private func quietLogError(_ error: Error) -> Bool {
        let text = errorMessage(error)
        return text.contains("does not have any commits") || text.contains("unknown revision")
    }

    func setLogFilters(_ update: (inout LogFilters) -> Void) async {
        update(&logFilters)
        await loadLog(reset: true)
    }

    func selectCommit(_ hash: String?, command: Bool = false, shift: Bool = false) async {
        guard let hash else {
            selectedCommitHash = nil
            selectedCommitHashes = []
            selectionAnchor = nil
            selectedCommit = nil
            selectedCommitNote = nil
            selectedPath = nil
            detailLoading = false
            return
        }
        if command {
            if selectedCommitHashes.contains(hash) {
                selectedCommitHashes.remove(hash)
                if selectedCommitHash == hash { selectedCommitHash = selectedCommitHashes.first }
            } else {
                selectedCommitHashes.insert(hash)
                selectedCommitHash = hash
            }
            selectionAnchor = hash
        } else if shift, let anchor = selectionAnchor,
                  let anchorIndex = log.firstIndex(where: { $0.hash == anchor }),
                  let index = log.firstIndex(where: { $0.hash == hash }) {
            let range = min(anchorIndex, index)...max(anchorIndex, index)
            selectedCommitHashes = Set(log[range].map { $0.hash })
            selectedCommitHash = hash
        } else {
            selectedCommitHashes = [hash]
            selectedCommitHash = hash
            selectionAnchor = hash
        }
        guard let primary = selectedCommitHash else {
            selectedCommit = nil
            selectedPath = nil
            detailLoading = false
            return
        }
        selectedCommitHash = primary
        detailLoading = true
        selectedCommitNote = nil
        selectedPath = nil
        detailTask?.cancel()
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        detailTask = Task { [weak self] in
            do {
                let detail = try await repository.commitDetail(hash: primary)
                let note = try? await repository.note(forCommit: primary)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.selectedCommitHash == primary else { return }
                    self.selectedCommit = detail
                    self.selectedCommitNote = note
                    self.detailLoading = false
                }
            } catch {
                if Task.isCancelled || error is CancellationError { return }
                if let gitError = error as? GitError, case .cancelled = gitError { return }
                await MainActor.run {
                    guard let self else { return }
                    self.detailLoading = false
                    if self.selectedCommitHash == primary { self.showToast(.error, self.errorMessage(error)) }
                }
            }
        }
    }

    func loadReflog() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        reflogLoading = true
        defer { reflogLoading = false }
        do {
            reflogEntries = try await repository.reflog(limit: 200)
        } catch {
            reflogEntries = []
            showToast(.error, errorMessage(error))
        }
    }

    func pushNotes(remote: String) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            let result = try await performOperation(kind: "note", title: "推送备注", worktree: currentWorktree) {
                try await withCredential(forRemote: remote, pushing: true) {
                    try await repository.pushNotes(remote: remote)
                }
            }
            if result.ok {
                if let hash = selectedCommitHash {
                    selectedCommitNote = try? await repository.note(forCommit: hash)
                }
                showToast(.success, "备注已推送")
                return true
            }
            lastError = result.message
            showToast(.error, result.message)
            return false
        } catch {
            lastError = errorMessage(error)
            showToast(.error, lastError ?? "推送备注失败")
            return false
        }
    }

    func fetchNotes(remote: String) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            let result = try await performOperation(kind: "note", title: "抓取备注", worktree: currentWorktree) {
                try await withCredential(forRemote: remote) {
                    try await repository.fetchNotes(remote: remote)
                }
            }
            if result.ok {
                if let hash = selectedCommitHash {
                    selectedCommitNote = try? await repository.note(forCommit: hash)
                }
                showToast(.success, "备注已抓取")
                return true
            }
            lastError = result.message
            showToast(.error, result.message)
            return false
        } catch {
            lastError = errorMessage(error)
            showToast(.error, lastError ?? "抓取备注失败")
            return false
        }
    }

    func saveCommitNote(commit hash: String, note text: String) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            _ = try await performOperation(kind: "note", title: "保存提交备注", worktree: currentWorktree) {
                try await repository.setNote(text, forCommit: hash)
            }
            if selectedCommitHash == hash {
                selectedCommitNote = try? await repository.note(forCommit: hash)
            }
            showToast(.success, "提交备注已保存")
            return true
        } catch {
            lastError = errorMessage(error)
            showToast(.error, lastError ?? "保存备注失败")
            return false
        }
    }

    func removeCommitNote(commit hash: String) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            _ = try await performOperation(kind: "note", title: "删除提交备注", worktree: currentWorktree) {
                try await repository.removeNote(forCommit: hash)
            }
            if selectedCommitHash == hash {
                selectedCommitNote = nil
            }
            showToast(.success, "提交备注已删除")
            return true
        } catch {
            lastError = errorMessage(error)
            showToast(.error, lastError ?? "删除备注失败")
            return false
        }
    }

    func loadMoreLog() async {
        guard logHasMore, !logLoading else { return }
        await loadLog(reset: false)
    }

    // MARK: - Diff tabs

    // MARK: - Bisect

    func loadBisectStatus() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        bisectStatus = await repository.bisectStatus()
    }

    func startBisect(bad: String, good: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "bisect", title: "开始 Bisect", worktree: currentWorktree, retry: nil) {
                try await repository.bisectStart(bad: bad, good: good)
            }
            bisectStepsLeft = GitRepository.bisectStepsLeft(in: result.output)
            if result.ok { showToast(.success, "Bisect 已开始") } else { showToast(.error, result.message) }
            await loadAll(history: true)
            await loadBisectStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func markBisect(good: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "bisect", title: good ? "标记 good" : "标记 bad", worktree: currentWorktree, retry: nil) {
                try await repository.bisectMark(good: good)
            }
            bisectStepsLeft = GitRepository.bisectStepsLeft(in: result.output)
            let firstBad = GitRepository.bisectFirstBad(in: result.output)
            if let firstBad {
                showToast(.success, "已定位首个坏提交 \(String(firstBad.prefix(8)))")
            } else if !result.ok {
                showToast(.error, result.message)
            }
            await loadAll(history: true)
            await loadBisectStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func skipBisect() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "bisect", title: "跳过 Bisect 提交", worktree: currentWorktree, retry: nil) {
                try await repository.bisectSkip()
            }
            bisectStepsLeft = GitRepository.bisectStepsLeft(in: result.output)
            if !result.ok { showToast(.error, result.message) }
            await loadAll(history: true)
            await loadBisectStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func resetBisect() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "bisect", title: "重置 Bisect", worktree: currentWorktree, retry: nil) {
                try await repository.bisectReset()
            }
            bisectStepsLeft = nil
            await loadAll(history: true)
            await loadBisectStatus()
            showToast(.success, "Bisect 已重置")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    // MARK: - Git Flow

    func loadGitFlowStatus() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        gitFlowStatus = await repository.gitFlowStatus()
    }

    func initializeGitFlow(master: String, develop: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "flow", title: "初始化 Git Flow", worktree: currentWorktree) {
                try await repository.gitFlowInitialize(master: master, develop: develop)
            }
            await loadAll(history: true)
            await loadGitFlowStatus()
            showToast(.success, "Git Flow 已初始化")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func startGitFlow(kind: GitFlowKind, name: String) async {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "flow", title: "开始 \(kind.rawValue) \(value)", worktree: currentWorktree) {
                try await repository.gitFlowStart(kind: kind, name: value)
            }
            await loadAll(history: true)
            await loadGitFlowStatus()
            showToast(.success, "已开始 \(value)")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func finishGitFlow(_ branch: GitFlowBranch) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "flow", title: "完成 \(branch.branch)", worktree: currentWorktree) {
                try await repository.gitFlowFinish(kind: branch.kind, name: branch.shortName)
            }
            if result.ok {
                showToast(.success, "\(branch.branch) 已完成")
            } else {
                showToast(.error, result.message)
            }
            await loadAll(history: true)
            await loadGitFlowStatus()
            if let operation = status?.operation {
                dialog = .conflict(operation)
            }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    // MARK: - Git LFS

    func loadLFSStatus() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        lfsLoading = true
        defer { lfsLoading = false }
        let status = await repository.lfsStatus()
        lfsStatus = status
        guard status.initialized else {
            lfsLocks = []
            lfsLockError = nil
            return
        }
        do {
            lfsLocks = try await repository.lfsLocks()
            lfsLockError = nil
        } catch {
            lfsLocks = []
            lfsLockError = errorMessage(error)
        }
    }

    func lockLFS(path: String) async {
        let value = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "lfs", title: "锁定 \(value)", worktree: currentWorktree) {
                try await repository.lfsLock(path: value)
            }
            await loadLFSStatus()
            showToast(.success, "已锁定 \(value)")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func unlockLFS(_ lock: LFSLock, force: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "lfs", title: force ? "强制解锁 \(lock.path)" : "解锁 \(lock.path)", worktree: currentWorktree) {
                try await repository.lfsUnlock(path: lock.path, force: force)
            }
            if result.ok { showToast(.success, "已解锁 \(lock.path)") } else { showToast(.error, result.message) }
            await loadLFSStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func installLFS() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "lfs", title: "初始化 Git LFS", worktree: currentWorktree) {
                try await repository.lfsInstallLocal()
            }
            await loadLFSStatus()
            showToast(.success, "Git LFS 已初始化")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func trackLFSPattern(_ pattern: String) async {
        let value = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "lfs", title: "追踪 (value)", worktree: currentWorktree) {
                try await repository.lfsTrack(value)
            }
            await loadAll(history: false)
            await loadLFSStatus()
            showToast(.success, "已追踪 (value)")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func untrackLFSPattern(_ pattern: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "lfs", title: "取消追踪 (pattern)", worktree: currentWorktree) {
                try await repository.lfsUntrack(pattern)
            }
            await loadAll(history: false)
            await loadLFSStatus()
            showToast(.success, "已取消追踪 (pattern)")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func pullLFSObjects() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "lfs", title: "拉取 LFS 对象", worktree: currentWorktree, retry: .lfsPull) {
                try await withCredential(forRemote: nil) {
                    try await repository.lfsPull()
                }
            }
            if result.ok { showToast(.success, "LFS 对象已拉取") } else { showToast(.error, result.message) }
            await loadLFSStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func fetchLFSObjects() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "lfs", title: "抓取 LFS 对象", worktree: currentWorktree, retry: .lfsFetch) {
                try await withCredential(forRemote: nil) {
                    try await repository.lfsFetch()
                }
            }
            if result.ok { showToast(.success, "LFS 对象已抓取") } else { showToast(.error, result.message) }
            await loadLFSStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func pruneLFSObjects() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "清理未引用的 LFS 对象？"
            alert.informativeText = "将删除本地未被引用的 Git LFS 对象，需要时可重新从远端下载。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "清理")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            let result = try await performOperation(kind: "lfs", title: "清理 LFS 对象", worktree: currentWorktree, retry: .lfsPrune) {
                try await repository.lfsPrune()
            }
            if result.ok { showToast(.success, "LFS 对象已清理") } else { showToast(.error, result.message) }
            await loadLFSStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    // MARK: - External tools

    func openExternalDiff(tab: DiffTab) async -> Bool {
        guard let tool = settings.externalDiffTool?.trimmingCharacters(in: .whitespacesAndNewlines), !tool.isEmpty else {
            showToast(.error, "请先在设置 → Diff 中配置外部 Diff 工具")
            return false
        }
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        let options = tab.options
        let oldPath = tab.diff?.oldPath ?? tab.path
        let oldData = await repository.fileVersionData(path: oldPath, side: .old, options: options)
        let newData = await repository.fileVersionData(path: tab.path, side: .new, options: options)
        do {
            let directory = try makeExternalToolDirectory(prefix: "Diff")
            let ext = URL(fileURLWithPath: tab.path).pathExtension
            let suffix = ext.isEmpty ? "" : ".\(ext)"
            let oldURL = directory.appendingPathComponent("old\(suffix)")
            let newURL = directory.appendingPathComponent("new\(suffix)")
            try (oldData ?? Data()).write(to: oldURL, options: .atomic)
            try (newData ?? Data()).write(to: newURL, options: .atomic)
            try await launchExternalTool(tool, arguments: [oldURL.path, newURL.path], worktree: currentWorktree)
            return true
        } catch {
            lastError = errorMessage(error)
            showToast(.error, lastError ?? "无法启动外部 Diff 工具")
            return false
        }
    }

    func openExternalMerge(path: String) async -> Bool {
        guard let tool = settings.mergeTool?.trimmingCharacters(in: .whitespacesAndNewlines), !tool.isEmpty else {
            showToast(.error, "请先在设置 → Diff 中配置外部合并工具")
            return false
        }
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        let versions = await repository.conflictVersions(path: path)
        guard versions.base != nil || versions.ours != nil || versions.theirs != nil else {
            showToast(.error, "无法读取冲突版本")
            return false
        }
        do {
            let directory = try makeExternalToolDirectory(prefix: "Merge")
            let ext = URL(fileURLWithPath: path).pathExtension
            let suffix = ext.isEmpty ? "" : ".\(ext)"
            let baseURL = directory.appendingPathComponent("base\(suffix)")
            let oursURL = directory.appendingPathComponent("ours\(suffix)")
            let theirsURL = directory.appendingPathComponent("theirs\(suffix)")
            try (versions.base ?? Data()).write(to: baseURL, options: .atomic)
            try (versions.ours ?? Data()).write(to: oursURL, options: .atomic)
            try (versions.theirs ?? Data()).write(to: theirsURL, options: .atomic)
            try await launchExternalTool(tool, arguments: [baseURL.path, oursURL.path, theirsURL.path], worktree: currentWorktree)
            return true
        } catch {
            lastError = errorMessage(error)
            showToast(.error, lastError ?? "无法启动外部合并工具")
            return false
        }
    }

    private func makeExternalToolDirectory(prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("GitTree\(prefix)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func launchExternalTool(_ tool: String, arguments: [String], worktree: String) async throws {
        let url = URL(fileURLWithPath: tool)
        if url.pathExtension.lowercased() == "app" {
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw GitError.message("外部工具不存在：\(tool)")
            }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.arguments = arguments
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
            return
        }
        let executable: URL
        if FileManager.default.isExecutableFile(atPath: url.path) {
            executable = url
        } else if let bundle = Bundle(path: url.path), let bundleExecutable = bundle.executableURL,
                  FileManager.default.isExecutableFile(atPath: bundleExecutable.path) {
            executable = bundleExecutable
        } else {
            throw GitError.message("外部工具不可执行：\(tool)")
        }
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: worktree)
        try process.run()
    }

    func openDiff(path: String, staged: Bool, commit: String? = nil, parent: String? = nil, untracked: Bool = false) async {
        guard let currentWorktree = worktree else { return }
        let options = RepoDiffOptions(
            worktree: currentWorktree,
            path: path,
            staged: staged,
            commit: commit,
            parent: parent,
            ignoreWhitespace: settings.ignoreWhitespace,
            contextLines: settings.contextLines,
            untracked: untracked
        )
        let key = "\(path)|\(staged)|\(commit ?? "worktree")"
        if let existing = diffTabs.first(where: { $0.key == key }) {
            mainView = .diff(existing.id)
            return
        }
        let tab = DiffTab(path: path, options: options)
        diffTabs.append(tab)
        mainView = .diff(tab.id)
        await loadDiff(id: tab.id)
    }

    func loadStashFiles(_ stash: StashEntry) async -> [ChangedFile]? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        return try? await repository.stashFiles(stash.selector)
    }

    func loadStashDiff(_ stash: StashEntry, path: String) async -> FileDiff? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        return try? await repository.stashDiff(stash.selector, path: path)
    }

    func openStashDiff(stash: StashEntry, path: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if let existing = diffTabs.first(where: { $0.key == "stash:\(stash.selector):\(path)" }) {
            mainView = .diff(existing.id)
            return
        }
        var tab = DiffTab(path: path, options: RepoDiffOptions(worktree: currentWorktree, path: path))
        tab.loading = true
        diffTabs.append(tab)
        mainView = .diff(tab.id)
        do {
            let diff = try await repository.stashDiff(stash.selector, path: path)
            if let index = diffTabs.firstIndex(where: { $0.id == tab.id }) {
                diffTabs[index].diff = diff
                diffTabs[index].loading = false
            }
        } catch {
            if let index = diffTabs.firstIndex(where: { $0.id == tab.id }) {
                diffTabs[index].loading = false
                diffTabs[index].error = errorMessage(error)
            }
        }
    }

    func loadDiff(id: UUID) async {
        guard let tabIndex = diffTabs.firstIndex(where: { $0.id == id }) else { return }
        let options = diffTabs[tabIndex].options
        guard let repository = await repository(for: options.worktree) else { return }
        do {
            let diff = try await repository.diff(options)
            guard let index = diffTabs.firstIndex(where: { $0.id == id }) else { return }
            diffTabs[index].diff = diff
            diffTabs[index].loading = false
            diffTabs[index].error = nil
        } catch {
            guard let index = diffTabs.firstIndex(where: { $0.id == id }) else { return }
            diffTabs[index].loading = false
            diffTabs[index].error = errorMessage(error)
        }
    }

    var canCycleTabs: Bool { tabOrder.count > 1 }

    var canCloseCurrentTab: Bool {
        switch mainView {
        case .diff, .blame: return true
        case .workingCopy, .log, .search: return false
        }
    }

    private var tabOrder: [MainViewKind] {
        var tabs: [MainViewKind] = [.workingCopy, .log, .search]
        tabs.append(contentsOf: blameTabs.map { .blame($0.id) })
        tabs.append(contentsOf: diffTabs.map { .diff($0.id) })
        return tabs
    }

    func selectNextTab() {
        let tabs = tabOrder
        guard tabs.count > 1 else { return }
        let index = tabs.firstIndex(of: mainView) ?? 0
        mainView = tabs[(index + 1) % tabs.count]
    }

    func selectPreviousTab() {
        let tabs = tabOrder
        guard tabs.count > 1 else { return }
        let index = tabs.firstIndex(of: mainView) ?? 0
        mainView = tabs[(index - 1 + tabs.count) % tabs.count]
    }

    func closeCurrentTab() {
        switch mainView {
        case .diff(let id): closeDiff(id)
        case .blame(let id): closeBlame(id)
        case .workingCopy, .log, .search: break
        }
    }

    func closeDiff(_ id: UUID) {
        diffTabs.removeAll { $0.id == id }
        if case .diff(let current) = mainView, current == id {
            mainView = .log
        }
    }

    func openBlame(path: String, revision: String? = nil) async {
        guard worktree != nil else { return }
        let resolvedRevision = revision ?? "HEAD"
        if let existing = blameTabs.first(where: { $0.key == "\(path)|\(resolvedRevision)" }) {
            mainView = .blame(existing.id)
            return
        }
        let tab = BlameTab(path: path, revision: resolvedRevision)
        blameTabs.append(tab)
        mainView = .blame(tab.id)
        await loadBlame(id: tab.id)
    }

    func loadBlame(id: UUID) async {
        guard let index = blameTabs.firstIndex(where: { $0.id == id }),
              let currentWorktree = worktree,
              let repository = await repository(for: currentWorktree) else { return }
        let tab = blameTabs[index]
        do {
            let lines = try await repository.blame(path: tab.path, revision: tab.revision == "HEAD" ? nil : tab.revision)
            guard let currentIndex = blameTabs.firstIndex(where: { $0.id == id }) else { return }
            blameTabs[currentIndex].lines = lines
            blameTabs[currentIndex].loading = false
            blameTabs[currentIndex].error = nil
        } catch {
            guard let currentIndex = blameTabs.firstIndex(where: { $0.id == id }) else { return }
            blameTabs[currentIndex].loading = false
            blameTabs[currentIndex].error = errorMessage(error)
        }
    }

    func closeBlame(_ id: UUID) {
        blameTabs.removeAll { $0.id == id }
        if case .blame(let current) = mainView, current == id {
            mainView = .log
        }
    }

    func showFileHistory(path: String) async {
        await setLogFilters { filters in
            filters.path = path
            filters.scope = "all"
        }
        mainView = .log
    }

    func showLog() {
        workspaceSection = .history
        mainView = .log
        if !logFilters.path.isEmpty {
            Task { await setLogFilters { $0.path = "" } }
        }
    }

    func clearFileHistoryFilter() async {
        await setLogFilters { $0.path = "" }
    }

    func applySelectedLines(tab: DiffTab, selected: Set<LineSelection>) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        guard tab.options.commit == nil, let diff = tab.diff else { return false }
        guard let patch = DiffPatchBuilder.linesPatch(diff: diff, selected: selected) else {
            showToast(.error, "当前文件不支持按行暂存")
            return false
        }
        let direction: HunkDirection = tab.options.staged ? .unstage : .stage
        do {
            try await withRepoGate(currentWorktree) {
                try await repository.applyHunk(path: tab.path, patch: patch, direction: direction)
            }
            await refreshStatus()
            await loadDiff(id: tab.id)
            showToast(.success, direction == .stage ? "已暂存所选行" : "已取消暂存所选行")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func applyHunk(tab: DiffTab, hunk: DiffHunk, direction: HunkDirection) async {
        guard let status, let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        let fileStatus = status.files.first(where: { $0.path == tab.path })?.displayStatus ?? "M"
        let patch = DiffPatchBuilder.hunkPatch(
            path: tab.path,
            status: fileStatus,
            oldPath: tab.diff?.oldPath,
            hunk: hunk
        )
        do {
            try await withRepoGate(currentWorktree) {
                try await repository.applyHunk(path: tab.path, patch: patch, direction: direction)
            }
            await refreshStatus()
            await loadDiff(id: tab.id)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    // MARK: - Staging

    func toggleStage(_ file: StatusFile, staged: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await withRepoGate(currentWorktree) {
                if staged {
                    try await repository.unstage([file.path])
                } else {
                    try await repository.stage([file.path])
                }
            }
            await refreshStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func stageFilePath(_ path: String, stage: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await withRepoGate(currentWorktree) {
                if stage {
                    try await repository.stage([path])
                } else {
                    try await repository.unstage([path])
                }
            }
            await refreshStatus()
            if let tab = diffTabs.first(where: { $0.path == path && $0.options.commit == nil }) {
                await loadDiff(id: tab.id)
            }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func stageAll() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await withRepoGate(currentWorktree) {
                try await repository.stageAll()
            }
            await refreshStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func unstageAll() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await withRepoGate(currentWorktree) {
                try await repository.unstageAll()
            }
            await refreshStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func discard(paths: [String], scope: DiscardScope) async {
        guard !paths.isEmpty, let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = paths.count == 1 ? "放弃 \(paths[0]) 的更改？" : "放弃 \(paths.count) 个文件的更改？"
            switch scope {
            case .both: alert.informativeText = "将同时从暂存区和工作区丢弃这些更改，此操作无法撤销。"
            case .index: alert.informativeText = "将从暂存区移除这些更改，工作区内容保留。"
            case .worktree: alert.informativeText = "将丢弃工作区中的更改。未跟踪文件会被删除。此操作无法撤销。"
            }
            alert.addButton(withTitle: "放弃更改")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            try await withRepoGate(currentWorktree) {
                try await repository.discard(paths, scope: scope)
            }
            diffTabs.removeAll { paths.contains($0.path) }
            if case .diff(let id) = mainView, diffTabs.contains(where: { $0.id == id }) == false {
                mainView = .log
            }
            await refreshStatus()
            showToast(.success, "更改已放弃")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    // MARK: - Commit

    func commit(message: String, options: CommitOptions = CommitOptions()) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        var options = options
        if settings.useAppIdentity, !settings.userName.isEmpty, !settings.userEmail.isEmpty {
            options.authorName = settings.userName
            options.authorEmail = settings.userEmail
        }
        let task = startTask(kind: "commit", title: "提交", worktree: currentWorktree, state: .queued)
        let cancellation = OperationCancellation()
        cancellations[task.id] = cancellation
        defer { cancellations[task.id] = nil }
        do {
            let hash = try await withRepoGate(currentWorktree) {
                if cancellation.isCancelled { throw GitError.cancelled }
                self.markTaskRunning(task)
                return try await GitOperationContext.$cancellation.withValue(cancellation) {
                    try await repository.commit(message: message, options: options)
                }
            }
            selectedCommitHash = hash
            selectedCommitHashes = [hash]
            selectionAnchor = hash
            selectedCommit = nil
            selectedPath = nil
            diffTabs.removeAll()
            mainView = .log
            drafts[currentWorktree] = nil
            StateStore.shared.mutate { state in state.drafts.removeValue(forKey: currentWorktree) }
            finishTask(task, error: nil)
            rememberCommitMessage(message)
            await loadAll(history: true)
            await selectCommit(hash)
            showToast(.success, "提交成功")
            return true
        } catch {
            if Self.isCancellation(error) {
                finishTaskCancelled(task)
                showToast(.info, "提交已取消")
            } else {
                finishTask(task, error: errorMessage(error))
                showToast(.error, errorMessage(error))
            }
            return false
        }
    }

    // MARK: - Network and operations

    @discardableResult
    private func performOperation<T>(
        kind: String,
        title: String,
        worktree currentWorktree: String,
        retry: RetryPlan? = nil,
        body: () async throws -> T
    ) async throws -> T {
        let task = startTask(kind: kind, title: title, worktree: currentWorktree, state: .queued)
        let cancellation = OperationCancellation()
        cancellations[task.id] = cancellation
        defer { cancellations[task.id] = nil }
        do {
            let value = try await withRepoGate(currentWorktree) {
                if cancellation.isCancelled { throw GitError.cancelled }
                self.markTaskRunning(task)
                return try await GitOperationContext.$cancellation.withValue(cancellation) {
                    try await body()
                }
            }
            if cancellation.isCancelled { throw GitError.cancelled }
            if let operation = value as? OperationResult, !operation.ok {
                finishTask(task, error: operation.message)
                if let retry { retryPlans[task.id] = retry }
            } else {
                finishTask(task, error: nil)
                retryPlans[task.id] = nil
            }
            return value
        } catch {
            if Self.isCancellation(error) {
                finishTaskCancelled(task)
                retryPlans[task.id] = nil
            } else {
                finishTask(task, error: errorMessage(error))
                if let retry { retryPlans[task.id] = retry }
            }
            throw error
        }
    }

    func canRetry(_ task: OperationTask) -> Bool {
        retryPlans[task.id] != nil
    }

    func retryTask(_ task: OperationTask) {
        guard let plan = retryPlans[task.id] else { return }
        retryPlans[task.id] = nil
        Task { await executeRetry(plan) }
    }

    private func executeRetry(_ plan: RetryPlan) async {
        switch plan {
        case .fetch(let remote, let all, let prune, let tags):
            await fetch(remote: remote, all: all, prune: prune, tags: tags)
        case .pull(let remote, let branch, let strategy, let autostash):
            await pull(remote: remote, branch: branch, strategy: strategy, autostash: autostash)
        case .push(let remote, let branch, let remoteBranch, let setUpstream, let force, let tags, let all):
            _ = await push(remote: remote, branch: branch, remoteBranch: remoteBranch, setUpstream: setUpstream, force: force, tags: tags, all: all)
        case .submoduleUpdate(let initialize, let remote):
            await updateSubmodules(initialize: initialize, remote: remote)
        case .submoduleSync:
            await syncSubmodules()
        case .stashApply(let stash, let pop, let restoreIndex):
            await stashApply(stash, pop: pop, restoreIndex: restoreIndex)
        case .shelfApply(let shelf, let pop):
            await applyShelf(shelf, pop: pop)
        case .lfsPull:
            await pullLFSObjects()
        case .lfsFetch:
            await fetchLFSObjects()
        case .lfsPrune:
            await pruneLFSObjects()
        case .clone(let url, let directory, let recursive):
            _ = await cloneRepository(url: url, directory: directory, recursive: recursive)
        case .customAction(let action):
            await runCustomAction(action)
        }
    }

    private func gateKey(for worktree: String) -> String {
        if let info, info.worktrees.contains(where: { $0.path == worktree }) {
            return info.id
        }
        return repos.first(where: { $0.openPath == worktree || $0.worktrees.contains(where: { $0.path == worktree }) })?.id ?? worktree
    }

    private func withRepoGate<T>(_ worktree: String, _ body: () async throws -> T) async throws -> T {
        let key = gateKey(for: worktree)
        await OperationGate.shared.acquire(key)
        do {
            let value = try await body()
            await OperationGate.shared.release(key)
            return value
        } catch {
            await OperationGate.shared.release(key)
            throw error
        }
    }

    private func markTaskRunning(_ task: OperationTask) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        if tasks[index].state == .cancelled { return }
        tasks[index].state = .running
        tasks[index].startedAt = Date()
        persistTasks()
    }

    private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let gitError = error as? GitError, case .cancelled = gitError { return true }
        return false
    }

    private func finishTaskCancelled(_ task: OperationTask) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].state = .cancelled
        tasks[index].error = nil
        tasks[index].endedAt = Date()
        persistTasks()
    }

    func fetch(remote: String?, all: Bool, prune: Bool, tags: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "fetch", title: all ? "抓取全部远端" : (remote.map { "抓取 \($0)" } ?? "抓取"), worktree: currentWorktree, retry: .fetch(remote: remote, all: all, prune: prune, tags: tags)) {
                try await withCredential(forRemote: remote, all: all) {
                    try await repository.fetch(FetchOptions(remote: remote, all: all, prune: prune, tags: tags))
                }
            }
            if result.ok {
                lastFetchAt = Date()
                backgroundFetchStatus = nil
                showToast(.success, "抓取完成")
            } else {
                showToast(.error, result.message)
            }
            await loadAll(history: false)
            dialog = nil
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func pull(remote: String?, branch: String?, strategy: PullStrategy, autostash: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "pull", title: "拉取", worktree: currentWorktree, retry: .pull(remote: remote, branch: branch, strategy: strategy, autostash: autostash)) {
                try await withCredential(forRemote: remote) {
                    try await repository.pull(PullOptions(remote: remote, branch: branch, strategy: strategy, autostash: autostash))
                }
            }
            if result.ok { showToast(.success, "拉取完成") } else { showToast(.error, result.message) }
            await loadAll(history: true)
            if let operation = status?.operation {
                dialog = .conflict(operation)
            } else {
                dialog = nil
            }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func push(remote: String?, branch: String?, remoteBranch: String?, setUpstream: Bool, force: Bool, tags: Bool = false, all: Bool = false) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            let result = try await performOperation(kind: "push", title: "推送", worktree: currentWorktree, retry: .push(remote: remote, branch: branch, remoteBranch: remoteBranch, setUpstream: setUpstream, force: force, tags: tags, all: all)) {
                try await withCredential(forRemote: remote, pushing: true) {
                    try await repository.push(PushOptions(
                        remote: remote,
                        branch: branch,
                        remoteBranch: remoteBranch,
                        setUpstream: setUpstream,
                        force: force ? .withLease : .none,
                        tags: tags,
                        all: all
                    ))
                }
            }
            if result.ok {
                showToast(.success, "推送完成")
                dialog = nil
                await loadAll(history: true)
                return true
            }
            showToast(.error, result.message)
            await loadAll(history: false)
            return false
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func merge(source: String, noFF: Bool, squash: Bool = false) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "merge", title: "合并 \(source)", worktree: currentWorktree) {
                try await repository.merge(MergeOptions(source: source, noFF: noFF, squash: squash))
            }
            if result.ok {
                showToast(.success, "合并完成")
                dialog = nil
            } else {
                showToast(.error, result.message)
            }
            await loadAll(history: true)
            if let operation = status?.operation {
                dialog = .conflict(operation)
            }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func prepareInteractiveRebase(commitHash: String) async -> (RebasePreparation?, String?) {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else {
            return (nil, "没有打开的仓库")
        }
        do {
            return (try await repository.prepareInteractiveRebase(from: commitHash), nil)
        } catch {
            return (nil, errorMessage(error))
        }
    }

    func performInteractiveRebase(base: String?, items: [RebaseTodoItem], autostash: Bool) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            let result = try await performOperation(kind: "rebase", title: "交互式变基", worktree: currentWorktree) {
                try await repository.interactiveRebase(base: base, items: items, autostash: autostash)
            }
            if result.ok {
                showToast(.success, "交互式变基完成")
            } else {
                showToast(.error, result.message)
            }
            await loadAll(history: true)
            if let operation = status?.operation {
                dialog = .conflict(operation)
            }
            return result.ok
        } catch {
            if !Self.isCancellation(error) { showToast(.error, errorMessage(error)) }
            return false
        }
    }

    func cherryPick(_ hash: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "cherry-pick", title: "拣选提交", worktree: currentWorktree) {
                try await repository.cherryPick([hash])
            }
            if result.ok { showToast(.success, "拣选完成") } else { showToast(.error, result.message) }
            await loadAll(history: true)
            if let operation = status?.operation { dialog = .conflict(operation) }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func cherryPickSelected() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        let hashes = log.enumerated()
            .filter { selectedCommitHashes.contains($0.element.hash) }
            .sorted { $0.offset > $1.offset }
            .map { $0.element.hash }
        guard hashes.count > 1 else { return }
        do {
            let result = try await performOperation(kind: "cherry-pick", title: "拣选 \(hashes.count) 个提交", worktree: currentWorktree) {
                try await repository.cherryPick(hashes)
            }
            if result.ok { showToast(.success, "已拣选 \(hashes.count) 个提交") } else { showToast(.error, result.message) }
            selectedCommitHashes = []
            selectedCommitHash = nil
            selectionAnchor = nil
            await loadAll(history: true)
            if let operation = status?.operation { dialog = .conflict(operation) }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func openCompareSelectedCommits() {
        let selected = log.enumerated().filter { selectedCommitHashes.contains($0.element.hash) }
        guard selected.count == 2 else {
            showToast(.error, "请选择两个提交进行比较")
            return
        }
        let ordered = selected.sorted { $0.offset > $1.offset }
        dialog = .compareCommits(base: ordered[0].element.hash, target: ordered[1].element.hash)
    }

    func loadCompareFiles(base: String, target: String) async -> [ChangedFile]? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        return try? await repository.compareFiles(base: base, target: target)
    }

    func loadCompareDiff(base: String, target: String, path: String) async -> FileDiff? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        return try? await repository.compareDiff(base: base, target: target, path: path)
    }

    func resetBranch(to hash: String, mode: ResetMode) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        if status?.operation != nil {
            showToast(.error, "请先完成当前合并/变基操作")
            return false
        }
        if mode == .hard && settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "硬重置当前分支？"
            alert.informativeText = "将把 HEAD、暂存区和工作区重置到所选提交，未提交的已跟踪更改会被丢弃。未跟踪文件不会被删除。"
            alert.alertStyle = .critical
            alert.addButton(withTitle: "硬重置")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
        }
        do {
            let result = try await performOperation(kind: "reset", title: "\(mode.title)到 \(String(hash.prefix(8)))", worktree: currentWorktree) {
                try await repository.reset(to: hash, mode: mode)
            }
            if result.ok {
                showToast(.success, "已重置到 \(String(hash.prefix(8)))")
                await loadAll(history: true)
            } else {
                showToast(.error, result.message)
            }
            return result.ok
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func revertCommit(_ hash: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "revert", title: "还原提交", worktree: currentWorktree) {
                try await repository.revert([hash])
            }
            if result.ok { showToast(.success, "还原完成") } else { showToast(.error, result.message) }
            await loadAll(history: true)
            if let operation = status?.operation { dialog = .conflict(operation) }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func rebase(onto branch: BranchInfo) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "rebase", title: "变基到 \(branch.name)", worktree: currentWorktree) {
                try await repository.rebase(onto: branch.name)
            }
            if result.ok { showToast(.success, "变基完成") } else { showToast(.error, result.message) }
            await loadAll(history: true)
            if let operation = status?.operation { dialog = .conflict(operation) }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func checkout(branch: BranchInfo) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await performOperation(kind: "checkout", title: "切换到 \(branch.name)", worktree: currentWorktree) {
                try await repository.checkoutBranch(branch.name)
            }
            dialog = nil
            await loadAll(history: true)
            showToast(.success, "已切换到 \(branch.name)")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func createBranch(name: String, startPoint: String, checkout: Bool) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            try await performOperation(kind: "branch", title: "创建分支 \(name)", worktree: currentWorktree) {
                try await repository.createBranch(name: name, startPoint: startPoint, checkout: checkout)
            }
            await loadAll(history: true)
            showToast(.success, "分支 \(name) 已创建")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func renameBranch(_ branch: BranchInfo, to newName: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != branch.name else { return }
        do {
            _ = try await performOperation(kind: "branch", title: "重命名分支 \(branch.name)", worktree: currentWorktree) {
                try await repository.renameBranch(branch.name, name)
            }
            await loadAll(history: false)
            showToast(.success, "分支已重命名为 \(name)")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func setUpstream(_ branch: BranchInfo, to upstream: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "branch", title: "设置上游 \(branch.name)", worktree: currentWorktree) {
                try await repository.setUpstream(branch: branch.name, upstream: upstream)
            }
            await loadAll(history: false)
            showToast(.success, "\(branch.name) 的上游已设为 \(upstream)")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func unsetUpstream(_ branch: BranchInfo) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "branch", title: "移除上游 \(branch.name)", worktree: currentWorktree) {
                try await repository.unsetUpstream(branch: branch.name)
            }
            await loadAll(history: false)
            showToast(.success, "已移除 \(branch.name) 的上游")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func deleteBranch(_ branch: BranchInfo, force: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "删除分支“\(branch.name)”？"
            alert.informativeText = branch.isRemote ? "将从远端删除此分支。" : "将删除本地分支。无法撤销。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            try await performOperation(kind: "branch", title: "删除分支 \(branch.name)", worktree: currentWorktree) {
                try await repository.deleteBranch(branch.name, force: force, remote: branch.isRemote ? branch.remoteName : nil)
            }
            await loadAll(history: false)
            showToast(.success, "分支已删除")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func createTag(name: String, target: String, message: String, push: Bool) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            try await performOperation(kind: "tag", title: "创建标签 \(name)", worktree: currentWorktree) {
                try await repository.createTag(TagOptions(name: name, target: target, message: message, push: push))
            }
            await loadAll(history: false)
            showToast(.success, "标签 \(name) 已创建")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func deleteTag(_ tag: TagInfo, remote: String?) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await performOperation(kind: "tag", title: "删除标签 \(tag.name)", worktree: currentWorktree) {
                try await repository.deleteTag(tag.name, remote: remote)
            }
            await loadAll(history: false)
            showToast(.success, "标签已删除")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func stashPush(message: String, includeUntracked: Bool, keepIndex: Bool = false) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            try await performOperation(kind: "stash", title: "贮藏更改", worktree: currentWorktree) {
                try await repository.stashPush(message: message, includeUntracked: includeUntracked, keepIndex: keepIndex)
            }
            await loadAll(history: false)
            showToast(.success, "更改已贮藏")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func stashApply(_ stash: StashEntry, pop: Bool, restoreIndex: Bool = false) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "stash", title: pop ? "弹出贮藏" : "应用贮藏", worktree: currentWorktree, retry: .stashApply(stash, pop: pop, restoreIndex: restoreIndex)) {
                try await repository.stashApply(stash.selector, pop: pop, restoreIndex: restoreIndex)
            }
            if result.ok { showToast(.success, pop ? "贮藏已弹出" : "贮藏已应用") } else { showToast(.error, result.message) }
            await loadAll(history: false)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func createBranchFromStash(_ stash: StashEntry, branch: String) async -> Bool {
        let name = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            _ = try await performOperation(kind: "stash", title: "从贮藏创建分支 \(name)", worktree: currentWorktree) {
                try await repository.stashBranch(stash.selector, branch: name)
            }
            await loadAll(history: true)
            showToast(.success, "已从贮藏创建分支 \(name)")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func stashDrop(_ stash: StashEntry) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "删除贮藏“\(stash.displayMessage)”？"
            alert.informativeText = "贮藏中的更改将被删除，无法撤销。工作区不会改变。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            try await performOperation(kind: "stash", title: "删除贮藏", worktree: currentWorktree) {
                try await repository.stashDrop(stash.selector)
            }
            await loadAll(history: false)
            showToast(.success, "贮藏已删除")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func resolveConflict(paths: [String], resolution: ConflictResolution) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await withRepoGate(currentWorktree) {
                try await repository.resolveConflict(paths: paths, resolution: resolution)
            }
            await refreshStatus()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func loadConflictDocument(path: String) async -> (document: ConflictFileDocument?, error: String?) {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else {
            return (nil, "没有打开的仓库")
        }
        do {
            return (try await repository.conflictDocument(path: path), nil)
        } catch {
            return (nil, errorMessage(error))
        }
    }

    func resolveConflictHunks(path: String, choices: [Int: ConflictChoice]) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            _ = try await performOperation(kind: "conflict", title: "逐块解决冲突", worktree: currentWorktree, retry: nil) {
                try await repository.resolveConflictHunks(path: path, choices: choices)
            }
            await refreshStatus()
            await loadAll(history: false)
            showToast(.success, "冲突已按块解决并暂存")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func loadConflictVersions(path: String) async -> (versions: ConflictVersions, working: Data?)? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        let versions = await repository.conflictVersions(path: path)
        let working = try? Data(contentsOf: URL(fileURLWithPath: currentWorktree).appendingPathComponent(path))
        return (versions, working)
    }

    func continueOperation(_ operation: RepoOperation) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "conflict", title: "继续\(operation.type.title)", worktree: currentWorktree) {
                try await repository.operationContinue(operation.type)
            }
            if result.ok {
                showToast(.success, "\(operation.type.title)已继续")
                dialog = nil
            } else {
                showToast(.error, result.message)
            }
            await loadAll(history: true)
            if let newOperation = status?.operation {
                dialog = .conflict(newOperation)
            }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func abortOperation(_ operation: RepoOperation) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "中止\(operation.type.title)？"
            alert.informativeText = "将恢复到操作开始前的状态，本次操作中已解决的冲突会丢失。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "中止")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            try await performOperation(kind: "conflict", title: "中止\(operation.type.title)", worktree: currentWorktree) {
                try await repository.operationAbort(operation.type)
            }
            dialog = nil
            showToast(.success, "操作已中止")
            await loadAll(history: true)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func skipOperation(_ operation: RepoOperation) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "conflict", title: "跳过当前提交", worktree: currentWorktree) {
                try await repository.operationSkip(operation.type)
            }
            if result.ok { showToast(.success, "已跳过当前提交") } else { showToast(.error, result.message) }
            await loadAll(history: true)
            if let newOperation = status?.operation {
                dialog = .conflict(newOperation)
            }
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func loadShelfFiles(_ shelf: ShelfRecord) async -> [ChangedFile]? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        return try? await repository.stashFiles(shelf.selector)
    }

    func loadShelfDiff(_ shelf: ShelfRecord, path: String) async -> FileDiff? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        return try? await repository.stashDiff(shelf.selector, path: path)
    }

    func shelveChanges(title: String, message: String, includeUntracked: Bool) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        let branch = info?.branch ?? "worktree"
        let titleText = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "\(branch) \(DateFormatter.shelfDate.string(from: Date()))" : title
        do {
            let record = try await performOperation(kind: "shelf", title: "搁置 \(titleText)", worktree: currentWorktree) {
                try await repository.createShelf(
                    id: UUID().uuidString,
                    title: titleText,
                    message: message,
                    includeUntracked: includeUntracked
                )
            }
            StateStore.shared.mutate { state in state.shelves.insert(record, at: 0) }
            shelves = StateStore.shared.state.shelves.filter { $0.repoID == record.repoID }
            commitPanelTab = .shelf
            await loadAll(history: false)
            showToast(.success, "更改已搁置")
            return true
        } catch {
            if !Self.isCancellation(error) { showToast(.error, errorMessage(error)) }
            return false
        }
    }

    func applyShelf(_ shelf: ShelfRecord, pop: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "shelf", title: pop ? "弹出搁置" : "应用搁置", worktree: currentWorktree, retry: .shelfApply(shelf, pop: pop)) {
                try await repository.applyShelf(shelf.id)
            }
            if result.ok {
                if pop {
                    try await withRepoGate(currentWorktree) {
                        try await repository.deleteShelf(shelf.id)
                    }
                    removeShelfRecord(shelf)
                }
                showToast(.success, pop ? "搁置已弹出" : "搁置已应用")
                commitPanelTab = .commit
            } else {
                showToast(.error, result.message)
                commitPanelTab = .commit
            }
            await loadAll(history: false)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func deleteShelf(_ shelf: ShelfRecord) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "删除搁置“\(shelf.title)”？"
            alert.informativeText = "将删除此搁置引用，无法撤销。工作区内容不会改变。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            _ = try await performOperation(kind: "shelf", title: "删除搁置", worktree: currentWorktree) {
                try await repository.deleteShelf(shelf.id)
            }
            removeShelfRecord(shelf)
            showToast(.success, "搁置已删除")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    private func removeShelfRecord(_ shelf: ShelfRecord) {
        StateStore.shared.mutate { state in
            state.shelves.removeAll { $0.id == shelf.id }
        }
        shelves = StateStore.shared.state.shelves.filter { $0.repoID == shelf.repoID }
    }

    func addSubmodule(url: String, path: String, branch: String) async -> Bool {
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else { showToast(.error, "子模块地址不能为空"); return false }
        guard !trimmedPath.isEmpty else { showToast(.error, "子模块路径不能为空"); return false }
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        let credential = await credential(forURL: trimmedURL)
        let branchName = branch.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let result = try await performOperation(kind: "submodule", title: "添加子模块 \(trimmedPath)", worktree: currentWorktree) {
                try await GitCredentialContext.$credential.withValue(credential) {
                    try await repository.addSubmodule(url: trimmedURL, path: trimmedPath, branch: branchName.isEmpty ? nil : branchName)
                }
            }
            if result.ok { showToast(.success, "子模块已添加") } else { showToast(.error, result.message) }
            await loadAll(history: false)
            return result.ok
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func removeSubmodule(_ submodule: SubmoduleInfo) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "移除子模块“\(submodule.path)”？"
            alert.informativeText = "将执行 submodule deinit 与 git rm，并删除对应的 .git/modules 目录。远端仓库不会被修改。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "移除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            let result = try await performOperation(kind: "submodule", title: "移除子模块 \(submodule.path)", worktree: currentWorktree) {
                try await repository.removeSubmodule(path: submodule.path)
            }
            if result.ok { showToast(.success, "子模块已移除") } else { showToast(.error, result.message) }
            await loadAll(history: false)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func updateSubmodules(initialize: Bool, remote: Bool = false) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "submodule", title: "更新子模块", worktree: currentWorktree, retry: .submoduleUpdate(initialize: initialize, remote: remote)) {
                try await repository.updateSubmodules(initialize: initialize, remote: remote)
            }
            if result.ok { showToast(.success, "子模块已更新") } else { showToast(.error, result.message) }
            await loadAll(history: false)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func syncSubmodules() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let result = try await performOperation(kind: "submodule", title: "同步子模块", worktree: currentWorktree, retry: .submoduleSync) {
                try await repository.syncSubmodules()
            }
            if result.ok { showToast(.success, "子模块地址已同步") } else { showToast(.error, result.message) }
            await loadAll(history: false)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    // MARK: - Credentials

    func addAccount(host rawHost: String, username rawUsername: String, password: String) -> Bool {
        let host = Self.normalizeCredentialHost(rawHost)
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else {
            lastError = "主机不能为空"
            return false
        }
        guard !username.isEmpty else {
            lastError = "用户名不能为空"
            return false
        }
        guard !password.isEmpty else {
            lastError = "密码或令牌不能为空"
            return false
        }
        do {
            try KeychainStore.setPassword(password, host: host, username: username)
            let account = CredentialAccount(host: host, username: username)
            var updated = StateStore.shared.state.accounts.filter { !($0.host == host && $0.username == username) }
            updated.append(account)
            StateStore.shared.mutate { $0.accounts = updated }
            accounts = updated
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func updateAccount(_ account: CredentialAccount, host rawHost: String, username rawUsername: String, password: String) -> Bool {
        let host = Self.normalizeCredentialHost(rawHost)
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else {
            lastError = "主机不能为空"
            return false
        }
        guard !username.isEmpty else {
            lastError = "用户名不能为空"
            return false
        }
        guard !password.isEmpty else {
            lastError = "密码或令牌不能为空"
            return false
        }
        let changed = host != account.host || username != account.username
        if changed, KeychainStore.password(host: host, username: username) != nil {
            lastError = "该主机下已存在同名账户"
            return false
        }
        do {
            try KeychainStore.setPassword(password, host: host, username: username)
            if changed {
                KeychainStore.deletePassword(host: account.host, username: account.username)
            }
            let updatedAccount = CredentialAccount(host: host, username: username, createdAt: account.createdAt)
            let updated = StateStore.shared.state.accounts.map { $0.id == account.id ? updatedAccount : $0 }
            StateStore.shared.mutate { $0.accounts = updated }
            accounts = updated
            lastError = nil
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    func testCredential(host rawHost: String, username rawUsername: String, password: String, url: String) async -> (ok: Bool, message: String) {
        let host = Self.normalizeCredentialHost(rawHost)
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, !username.isEmpty, !password.isEmpty else {
            return (false, "请先填写主机、用户名与密码/令牌")
        }
        let target = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return (false, "请填写测试仓库 URL") }
        let credential = GitCredential(host: host, username: username, password: password)
        do {
            let count = try await GitCredentialContext.$credential.withValue(credential) {
                try await GitCloneService.testRemote(target)
            }
            return (true, count == 0 ? "认证成功，远端为空仓库" : "认证成功，发现 \(count) 个分支")
        } catch {
            return (false, errorMessage(error))
        }
    }

    func removeAccount(_ account: CredentialAccount) {
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "移除账户“\(account.host)”？"
            alert.informativeText = "将同时删除 macOS 钥匙串中的对应凭据。此操作无法撤销。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "移除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        KeychainStore.deletePassword(host: account.host, username: account.username)
        let updated = StateStore.shared.state.accounts.filter { $0.id != account.id }
        StateStore.shared.mutate { $0.accounts = updated }
        accounts = updated
        if settings.defaultAccounts?[account.host] == account.username {
            var next = settings
            next.defaultAccounts?.removeValue(forKey: account.host)
            saveSettings(next)
        }
    }

    private func gitCredential(forHost host: String) async -> GitCredential? {
        guard let account = CredentialSelection.preferredAccount(for: host, accounts: accounts, defaults: settings.defaultAccounts ?? [:]) else { return nil }
        let password = await Task.detached(priority: .userInitiated) {
            KeychainStore.password(host: account.host, username: account.username)
        }.value
        guard let password else { return nil }
        return GitCredential(host: host, username: account.username, password: password)
    }

    func credential(forURL urlString: String) async -> GitCredential? {
        guard let host = Self.credentialHost(from: urlString) else { return nil }
        return await gitCredential(forHost: host)
    }

    private func credential(forRemote remote: String?, pushing: Bool = false, all: Bool = false) async -> GitCredential? {
        let candidates: [RemoteInfo]
        if all {
            candidates = remotes
        } else if let remote, let match = remotes.first(where: { $0.name == remote }) {
            candidates = [match]
        } else if let origin = remotes.first(where: { $0.name == "origin" }) {
            candidates = [origin]
        } else {
            candidates = Array(remotes.prefix(1))
        }
        let hosts = Set(candidates.compactMap { Self.credentialHost(from: pushing ? ($0.pushUrl ?? $0.url) : $0.url) })
        guard hosts.count == 1, let host = hosts.first else { return nil }
        return await gitCredential(forHost: host)
    }

    private func withCredential<T>(forRemote remote: String?, pushing: Bool = false, all: Bool = false, _ body: () async throws -> T) async rethrows -> T {
        let credential = await credential(forRemote: remote, pushing: pushing, all: all)
        return try await GitCredentialContext.$credential.withValue(credential) {
            try await body()
        }
    }

    static func credentialHost(from urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", let host = url.host else { return nil }
        if let port = url.port { return "\(host.lowercased()):\(port)" }
        return host.lowercased()
    }

    static func normalizeCredentialHost(_ host: String) -> String {
        var value = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasPrefix("https://") { value = String(value.dropFirst(8)) }
        if value.hasPrefix("http://") { value = String(value.dropFirst(7)) }
        if let slash = value.firstIndex(of: "/") { value = String(value[..<slash]) }
        if let at = value.lastIndex(of: "@") { value = String(value[value.index(after: at)...]) }
        return value
    }

    func addRemote(name: String, url: String, pushUrl: String) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            try await performOperation(kind: "remote", title: "添加远端 \(name)", worktree: currentWorktree) {
                try await repository.addRemote(name: name, url: url, pushUrl: pushUrl.isEmpty ? nil : pushUrl)
            }
            await loadAll(history: false)
            startBackgroundFetching()
            showToast(.success, "远端已添加")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func removeRemote(_ remote: RemoteInfo) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "移除远端“\(remote.name)”？"
            alert.informativeText = "将删除本地对 \(remote.url) 的配置。远端服务器上的仓库不会被删除。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "移除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            try await performOperation(kind: "remote", title: "移除远端 \(remote.name)", worktree: currentWorktree) {
                try await repository.removeRemote(remote.name)
            }
            await loadAll(history: false)
            startBackgroundFetching()
            showToast(.success, "远端已移除")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func setRemoteUrl(_ remote: RemoteInfo, url: String, pushUrl: String) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            try await performOperation(kind: "remote", title: "编辑远端 \(remote.name)", worktree: currentWorktree) {
                try await repository.setRemoteUrl(name: remote.name, url: url, pushUrl: pushUrl.isEmpty ? nil : pushUrl)
            }
            await loadAll(history: false)
            showToast(.success, "远端已更新")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    // MARK: - Worktrees

    func addWorktree(path: String, branch: String, createBranch: Bool, startPoint: String) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            _ = try await performOperation(kind: "worktree", title: "添加工作树 \(branch)", worktree: currentWorktree) {
                try await repository.addWorktree(WorktreeAddOptions(
                    path: path,
                    branch: branch,
                    createBranch: createBranch,
                    startPoint: startPoint.isEmpty ? nil : startPoint
                ))
            }
            await loadAll(history: false)
            showToast(.success, "工作树已添加")
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func removeWorktree(_ worktreeInfo: WorktreeInfo) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "移除工作树“\(worktreeInfo.displayName)”？"
            alert.informativeText = "将移除 \(worktreeInfo.path)。分支本身会保留。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "移除")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        do {
            try await performOperation(kind: "worktree", title: "移除工作树", worktree: currentWorktree) {
                try await repository.removeWorktree(path: worktreeInfo.path, force: false)
            }
            await loadAll(history: false)
            showToast(.success, "工作树已移除")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func pruneWorktrees() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            try await repository.pruneWorktrees()
            await loadAll(history: false)
            showToast(.success, "工作树记录已清理")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    // MARK: - Clone / initialize

    func environmentChecks() async -> [EnvironmentCheckItem] {
        var items: [EnvironmentCheckItem] = []

        if installation.available {
            items.append(EnvironmentCheckItem(
                id: "git",
                title: "Git 可执行文件",
                detail: "\(installation.version ?? "Git 已就绪") · \(installation.path ?? "")",
                status: .ok,
                action: .gitSettings
            ))
        } else {
            items.append(EnvironmentCheckItem(
                id: "git",
                title: "Git 可执行文件",
                detail: "未检测到 Git。请安装 Git 或在设置中指定路径；写操作会被禁用。",
                status: .error,
                action: .gitSettings
            ))
        }

        if settings.useAppIdentity, !settings.userName.isEmpty, !settings.userEmail.isEmpty {
            items.append(EnvironmentCheckItem(
                id: "identity",
                title: "提交身份",
                detail: "\(settings.userName) <\(settings.userEmail)>（App 身份）",
                status: .ok,
                action: .generalSettings
            ))
        } else if let identity = await gitIdentity() {
            items.append(EnvironmentCheckItem(
                id: "identity",
                title: "提交身份",
                detail: "\(identity.name) <\(identity.email)>（Git 配置）",
                status: .ok,
                action: .generalSettings
            ))
        } else {
            items.append(EnvironmentCheckItem(
                id: "identity",
                title: "提交身份",
                detail: "未配置 user.name / user.email。仍可只读浏览，提交前需要补齐。",
                status: .warning,
                action: .generalSettings
            ))
        }

        let projectDirectory = (settings.defaultProjectDir as NSString?)?.expandingTildeInPath
        if let projectDirectory, !projectDirectory.isEmpty {
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: projectDirectory, isDirectory: &isDirectory)
            items.append(EnvironmentCheckItem(
                id: "projects",
                title: "默认项目目录",
                detail: exists && isDirectory.boolValue ? projectDirectory : "目录不存在：\(projectDirectory)",
                status: exists && isDirectory.boolValue ? .ok : .warning,
                action: .generalSettings
            ))
        } else {
            items.append(EnvironmentCheckItem(
                id: "projects",
                title: "默认项目目录",
                detail: "未设置，克隆目标默认为 ~/Desktop。",
                status: .info,
                action: .generalSettings
            ))
        }

        if let key = settings.sshKeyPath?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty {
            let path = (key as NSString).expandingTildeInPath
            let exists = FileManager.default.fileExists(atPath: path)
            items.append(EnvironmentCheckItem(
                id: "ssh",
                title: "SSH 私钥",
                detail: exists ? path : "私钥文件不存在：\(path)",
                status: exists ? .ok : .error,
                action: .gitSettings
            ))
        } else {
            items.append(EnvironmentCheckItem(
                id: "ssh",
                title: "SSH 认证",
                detail: "未指定私钥，使用系统 ssh-agent 与 ~/.ssh/config；需要密码时会弹出原生提示。",
                status: .info,
                action: .gitSettings
            ))
        }

        items.append(EnvironmentCheckItem(
            id: "accounts",
            title: "HTTPS 凭据账户",
            detail: accounts.isEmpty ? "尚未保存账户；私有 HTTPS 仓库需要凭据。" : "已保存 \(accounts.count) 个账户。",
            status: accounts.isEmpty ? .info : .ok,
            action: .accountSettings
        ))

        if let info {
            items.append(EnvironmentCheckItem(
                id: "repository",
                title: "当前仓库",
                detail: "\(info.name) · \(info.branch ?? (info.detached ? "detached HEAD" : "空仓库"))",
                status: .ok,
                action: nil
            ))
        } else {
            items.append(EnvironmentCheckItem(
                id: "repository",
                title: "当前仓库",
                detail: "尚未打开仓库，可以从欢迎页打开、克隆或初始化。",
                status: .info,
                action: nil
            ))
        }
        return items
    }

    private func gitIdentity() async -> (name: String, email: String)? {
        guard installation.available else { return nil }
        func value(_ key: String) async -> String? {
            var args = ["config"]
            if worktree == nil { args.append("--global") }
            args += ["--get", key]
            guard let result = try? await GitRunner.shared.run(args, cwd: worktree, timeout: 30), result.exitCode == 0 else { return nil }
            let text = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
        guard let name = await value("user.name"), let email = await value("user.email") else { return nil }
        return (name, email)
    }

    func testRemoteConnection(url: String) async -> (ok: Bool, message: String) {
        do {
            let credential = await credential(forURL: url)
            let count = try await GitCredentialContext.$credential.withValue(credential) {
                try await GitCloneService.testRemote(url)
            }
            return (true, count == 0 ? "连接成功，未发现分支（空仓库）" : "连接成功，发现 \(count) 个分支")
        } catch {
            return (false, errorMessage(error))
        }
    }

    func cloneRepository(url: String, directory: String, recursive: Bool) async -> Bool {
        cloneInProgress = true
        cloneProgress = CloneProgress(phase: "准备", percent: 0, detail: "正在启动 git clone…")
        let control = CloneControl()
        cloneControl = control
        defer {
            cloneInProgress = false
            cloneControl = nil
        }
        let task = startTask(kind: "clone", title: "克隆仓库", worktree: nil)
        do {
            let credential = await credential(forURL: url)
            try await GitCredentialContext.$credential.withValue(credential) {
                try await GitCloneService.clone(
                    CloneRequest(url: url, directory: directory, recursive: recursive),
                    control: control
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.cloneProgress = progress
                    }
                }
            }
            finishTask(task, error: nil)
            cloneProgress = CloneProgress(phase: "完成", percent: 100, detail: "克隆完成")
            let opened = await openRepository(path: directory, activate: true)
            if opened { showToast(.success, "仓库已克隆") }
            dialog = nil
            return opened
        } catch {
            if let gitError = error as? GitError, case .cancelled = gitError {
                cancelTaskRecord(task)
                let message = "克隆已取消。目标目录中可能保留了部分文件，请检查后再删除或重试。"
                lastError = message
                showToast(.info, message)
                return false
            }
            finishTask(task, error: errorMessage(error))
            retryPlans[task.id] = .clone(url: url, directory: directory, recursive: recursive)
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func cancelClone() {
        cloneControl?.cancel()
    }

    func initializeRepository(path: String, branch: String, readme: Bool) async -> Bool {
        let task = startTask(kind: "init", title: "初始化仓库", worktree: nil)
        do {
            try await GitRepositoryFactory.initialize(path: path, branch: branch, readme: readme)
            finishTask(task, error: nil)
            let opened = await openRepository(path: path, activate: true)
            if opened {
                showToast(.success, "仓库已初始化")
                dialog = nil
            }
            return opened
        } catch {
            finishTask(task, error: errorMessage(error))
            showToast(.error, errorMessage(error))
            return false
        }
    }

    // MARK: - Bookmarks

    var isCurrentBookmarked: Bool {
        guard let target = info?.openPath else { return false }
        return bookmarks.contains(where: { $0.path == target })
    }

    func toggleBookmark() {
        guard let target = info?.openPath else { return }
        if bookmarks.contains(where: { $0.path == target }) {
            bookmarks.removeAll { $0.path == target }
        } else {
            let bookmarkName = (target as NSString).lastPathComponent
            bookmarks.append(Bookmark(path: target, name: bookmarkName, addedAt: Date()))
        }
        persistBookmarks()
    }

    func addBookmark(path: String? = nil, name: String? = nil, groupID: String? = nil) {
        guard let target = path ?? info?.openPath else { return }
        if let index = bookmarks.firstIndex(where: { $0.path == target }) {
            bookmarks[index].name = name ?? bookmarks[index].name
            bookmarks[index].groupID = groupID ?? bookmarks[index].groupID
        } else {
            let bookmarkName = name ?? (target as NSString).lastPathComponent
            bookmarks.append(Bookmark(path: target, name: bookmarkName, addedAt: Date(), groupID: groupID))
        }
        persistBookmarks()
    }

    func addBookmarkGroup(name rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        bookmarkGroups.append(BookmarkGroup(name: name))
        persistBookmarks()
    }

    func renameBookmarkGroup(_ group: BookmarkGroup, name rawName: String) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = bookmarkGroups.firstIndex(where: { $0.id == group.id }) else { return }
        bookmarkGroups[index].name = name
        persistBookmarks()
    }

    func removeBookmarkGroup(_ group: BookmarkGroup) {
        if settings.confirmDestructive {
            let alert = NSAlert()
            alert.messageText = "删除分组“\(group.name)”？"
            alert.informativeText = "分组内的收藏会移到“未分组”，不会删除项目或文件。"
            alert.alertStyle = .warning
            alert.addButton(withTitle: "删除分组")
            alert.addButton(withTitle: "取消")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        bookmarkGroups.removeAll { $0.id == group.id }
        for index in bookmarks.indices where bookmarks[index].groupID == group.id {
            bookmarks[index].groupID = nil
        }
        persistBookmarks()
    }

    func moveBookmark(_ bookmark: Bookmark, toGroup groupID: String?) {
        guard let index = bookmarks.firstIndex(where: { $0.path == bookmark.path }) else { return }
        bookmarks[index].groupID = groupID
        persistBookmarks()
    }

    func removeBookmark(_ bookmark: Bookmark) {
        bookmarks.removeAll { $0.path == bookmark.path }
        persistBookmarks()
    }

    func renameBookmark(_ bookmark: Bookmark, name: String) {
        if let index = bookmarks.firstIndex(where: { $0.path == bookmark.path }) {
            bookmarks[index].name = name
            persistBookmarks()
        }
    }

    private func persistBookmarks() {
        StateStore.shared.mutate { state in
            state.bookmarks = self.bookmarks
            state.bookmarkGroups = self.bookmarkGroups
        }
    }

    func forgetRecent(_ project: RecentProject) {
        recent.removeAll { $0.path == project.path }
        StateStore.shared.mutate { state in state.recent = self.recent }
    }

    func runCustomAction(_ action: CustomAction) async {
        guard let currentWorktree = worktree else { return }
        let command = action.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            showToast(.error, "自定义操作没有可执行文件")
            return
        }
        let task = startTask(kind: "action", title: action.name.isEmpty ? "自定义操作" : action.name, worktree: currentWorktree)
        let cwd: String
        if action.cwd.isEmpty {
            cwd = currentWorktree
        } else if action.cwd.hasPrefix("/") {
            cwd = action.cwd
        } else {
            cwd = URL(fileURLWithPath: currentWorktree).appendingPathComponent(action.cwd).path
        }
        do {
            let output = try await runProcess(command: command, arguments: Self.tokenizeArguments(action.args), cwd: cwd)
            guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
            tasks[index].state = .success
            tasks[index].detail = output.isEmpty ? "完成" : String(output.prefix(4000))
            tasks[index].endedAt = Date()
            persistTasks()
            showToast(.success, output.isEmpty ? "自定义操作完成" : "自定义操作完成（输出已记录到操作中心）")
        } catch {
            finishTask(task, error: errorMessage(error))
            retryPlans[task.id] = .customAction(action)
            showToast(.error, errorMessage(error))
        }
    }

    private static func tokenizeArguments(_ input: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character?
        for character in input {
            if let activeQuote = quote {
                if character == activeQuote { quote = nil } else { current.append(character) }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == " " || character == "\t" {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    private func runProcess(command: String, arguments: [String], cwd: String) async throws -> String {
        let executable: String
        if command.hasPrefix("/") || command.hasPrefix("./") {
            executable = command.hasPrefix("/") ? command : URL(fileURLWithPath: cwd).appendingPathComponent(command).path
        } else if let path = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init).first(where: { FileManager.default.isExecutableFile(atPath: $0 + "/" + command) }) {
            executable = path + "/" + command
        } else {
            throw GitError.message("找不到可执行文件：\(command)")
        }
        guard FileManager.default.isExecutableFile(atPath: executable) else {
            throw GitError.message("不可执行：\(executable)")
        }
        return try await withCheckedThrowingContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            process.terminationHandler = { finished in
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if finished.terminationStatus == 0 {
                    continuation.resume(returning: output)
                } else {
                    continuation.resume(throwing: GitError.message(output.isEmpty ? "自定义操作退出码 \(finished.terminationStatus)" : output))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func loadRepoConfig() async -> RepoConfig? {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return nil }
        return await repository.config()
    }

    func setLocalConfig(_ key: String, value: String?) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            try await repository.setConfig(key: key, value: value, scope: .local)
            return true
        } catch {
            showToast(.error, errorMessage(error))
            return false
        }
    }

    func openStateFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([StateStore.shared.stateFileURL])
    }

    // MARK: - Settings

    func saveSettings(_ newSettings: AppSettings) {
        settings = newSettings
        GitRunner.shared.setConfiguredPath(newSettings.gitPath)
        GitRunner.shared.setSSHKeyPath(newSettings.sshKeyPath)
        GitRunner.shared.setSSHAskPassEnabled(newSettings.sshAskPassEnabled ?? true)
        installation = GitRunner.shared.detect()
        applyAppearance()
        StateStore.shared.mutate { state in state.settings = newSettings }
        startBackgroundFetching()
        NotificationCenter.default.post(name: .gitTreeSettingsChanged, object: nil)
    }

    // MARK: - Background fetch

    private func startBackgroundFetching() {
        backgroundFetchTask?.cancel()
        backgroundFetchTask = nil
        guard settings.backgroundFetch, worktree != nil, !remotes.isEmpty else { return }
        let interval = TimeInterval(max(1, settings.backgroundFetchInterval) * 60)
        backgroundFetchTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                await self.performBackgroundFetch()
            }
        }
    }

    private func triggerFetchOnOpenIfNeeded() {
        guard settings.fetchOnOpen, !remotes.isEmpty else { return }
        if let lastFetchAt, Date().timeIntervalSince(lastFetchAt) < 60 { return }
        Task { await performBackgroundFetch(force: true) }
    }

    private func performBackgroundFetch(force: Bool = false) async {
        guard !backgroundFetchInFlight else { return }
        guard force || settings.backgroundFetch else { return }
        guard let currentWorktree = worktree,
              let repository = await repository(for: currentWorktree),
              !remotes.isEmpty,
              let remote = remotes.first(where: { $0.name == "origin" }) ?? remotes.first else { return }
        backgroundFetchInFlight = true
        defer { backgroundFetchInFlight = false }
        let credential = await credential(forRemote: remote.name)
        do {
            let result = try await withRepoGate(currentWorktree) {
                try await GitCredentialContext.$credential.withValue(credential) {
                    try await repository.fetch(FetchOptions(remote: remote.name, all: false, prune: false, tags: false))
                }
            }
            guard worktree == currentWorktree else { return }
            if result.ok {
                lastFetchAt = Date()
                backgroundFetchStatus = nil
                await loadAll(history: false)
            } else {
                backgroundFetchStatus = result.message.split(separator: "\n").first.map(String.init) ?? result.message
            }
        } catch {
            if Self.isCancellation(error) { return }
            guard worktree == currentWorktree else { return }
            backgroundFetchStatus = errorMessage(error).split(separator: "\n").first.map(String.init) ?? "后台抓取失败"
        }
    }

    private func applyAppearance() {
        switch settings.theme {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    // MARK: - Drafts

    private func applyCommitTemplateIfNeeded(worktree path: String) async {
        guard !templateAppliedWorktrees.contains(path) else { return }
        templateAppliedWorktrees.insert(path)
        guard drafts[path] == nil else { return }
        guard let repository = await repository(for: path) else { return }
        let template = await repository.config().commitTemplate
        guard let template else { return }
        guard !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        drafts[path] = template
        StateStore.shared.mutate { state in state.drafts[path] = template }
    }

    private func rememberCommitMessage(_ message: String) {
        let normalized = message.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        recentCommitMessages.removeAll { $0 == normalized }
        recentCommitMessages.insert(normalized, at: 0)
        if recentCommitMessages.count > 20 {
            recentCommitMessages = Array(recentCommitMessages.prefix(20))
        }
        StateStore.shared.mutate { state in state.recentCommitMessages = self.recentCommitMessages }
    }

    func clearCommitMessageHistory() {
        recentCommitMessages = []
        StateStore.shared.mutate { state in state.recentCommitMessages = [] }
    }

    func draft(for worktree: String) -> String {
        drafts[worktree] ?? ""
    }

    func setDraft(_ text: String) {
        guard let currentWorktree = worktree else { return }
        let value = text.isEmpty ? nil : text
        drafts[currentWorktree] = value
        StateStore.shared.mutate { state in
            if let value {
                state.drafts[currentWorktree] = value
            } else {
                state.drafts.removeValue(forKey: currentWorktree)
            }
        }
    }

    var currentDraft: String {
        guard let worktree else { return "" }
        return drafts[worktree] ?? ""
    }

    // MARK: - Tasks

    @discardableResult
    private func startTask(kind: String, title: String, worktree: String?, state: TaskState = .running) -> OperationTask {
        let task = OperationTask(kind: kind, title: title, worktree: worktree, state: state, startedAt: Date())
        tasks.insert(task, at: 0)
        if tasks.count > 200 { tasks = Array(tasks.prefix(200)) }
        persistTasks()
        return task
    }

    private func finishTask(_ task: OperationTask, error: String?) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].state = error == nil ? .success : .failure
        tasks[index].error = error
        tasks[index].endedAt = Date()
        persistTasks()
    }

    private func cancelTaskRecord(_ task: OperationTask) {
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].state = .cancelled
        tasks[index].endedAt = Date()
        persistTasks()
    }

    private func persistTasks() {
        let local = tasks
        StateStore.shared.mutate { state in
            state.operationLog = Self.mergeTasks(state.operationLog, local)
        }
        NotificationCenter.default.post(name: .gitTreeTasksChanged, object: nil)
    }

    func clearTasks() {
        tasks.removeAll()
        retryPlans.removeAll()
        StateStore.shared.mutate { state in state.operationLog = [] }
        NotificationCenter.default.post(name: .gitTreeTasksChanged, object: nil)
    }

    func cancelTask(_ task: OperationTask) {
        if let cancellation = cancellations[task.id] {
            if let index = tasks.firstIndex(where: { $0.id == task.id }) {
                if tasks[index].state == .queued {
                    tasks[index].state = .cancelled
                    tasks[index].endedAt = Date()
                } else {
                    tasks[index].detail = "正在取消…"
                }
                persistTasks()
            }
            cancellation.cancel()
            return
        }
        if task.kind == "clone", let cloneControl {
            cloneControl.cancel()
            return
        }
        // The task may have been started by another window. Ask every model to
        // cancel its matching operation, then fall back to marking the shared
        // record cancelled if no owner responds.
        NotificationCenter.default.post(name: .gitTreeCancelTask, object: nil, userInfo: ["taskID": task.id])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self else { return }
            guard let index = self.tasks.firstIndex(where: { $0.id == task.id }) else { return }
            if self.tasks[index].state == .queued || self.tasks[index].state == .running {
                self.tasks[index].state = .cancelled
                self.tasks[index].endedAt = Date()
                self.persistTasks()
            }
        }
    }

    // MARK: - UI helpers

    func openDialog(_ state: DialogState) {
        lastError = nil
        dialog = state
    }

    func closeDialog() {
        dialog = nil
    }

    func showToast(_ level: ToastMessage.Level, _ message: String) {
        if level == .error { lastError = message }
        let toast = ToastMessage(level: level, message: message)
        toasts.append(toast)
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: level == .error ? 8_000_000_000 : 4_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.toasts.removeAll { $0.id == toast.id }
            }
        }
        toastTasks[toast.id] = task
    }

    // MARK: - File Search

    func searchFiles(query: String, caseSensitive: Bool, wholeWord: Bool) async -> (matches: [FileSearchMatch], error: String?) {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else {
            return ([], "没有打开的仓库")
        }
        do {
            let matches = try await repository.searchFiles(query: query, caseSensitive: caseSensitive, wholeWord: wholeWord)
            return (matches, nil)
        } catch {
            return ([], errorMessage(error))
        }
    }

    func loadFileContent(path: String) async -> (content: String?, error: String?) {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else {
            return (nil, "没有打开的仓库")
        }
        do {
            return (try await repository.workingFileContent(path: path), nil)
        } catch {
            return (nil, errorMessage(error))
        }
    }

    // MARK: - Hooks

    func loadHooks() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        hooks = await repository.hooks()
    }

    func installHookSample(_ name: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "hook", title: "安装 Hook \(name)", worktree: currentWorktree) {
                try await repository.installHookSample(name)
            }
            await loadHooks()
            showToast(.success, "已创建 \(name) Hook")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func setHookExecutable(_ name: String, enabled: Bool) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            _ = try await performOperation(kind: "hook", title: enabled ? "启用 Hook \(name)" : "禁用 Hook \(name)", worktree: currentWorktree) {
                try await repository.setHookExecutable(name, executable: enabled)
            }
            await loadHooks()
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func openHooksDirectory() {
        guard let currentWorktree = worktree else { return }
        Task {
            guard let repository = await repository(for: currentWorktree) else { return }
            let path = await repository.hooksDirectory()
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }

    // MARK: - Patches

    func cleanPreview(includeIgnored: Bool) async -> (paths: [String], error: String?) {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else {
            return ([], "没有打开的仓库")
        }
        do {
            return (try await repository.cleanPreview(includeIgnored: includeIgnored), nil)
        } catch {
            return ([], errorMessage(error))
        }
    }

    func cleanUntracked(includeIgnored: Bool) async -> Bool {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return false }
        do {
            let result = try await performOperation(kind: "clean", title: "清理未跟踪文件", worktree: currentWorktree) {
                try await repository.cleanUntracked(includeIgnored: includeIgnored)
            }
            if result.ok {
                showToast(.success, result.message)
                await loadAll(history: false)
                return true
            }
            lastError = result.message
            showToast(.error, result.message)
            return false
        } catch {
            lastError = errorMessage(error)
            showToast(.error, lastError ?? "清理失败")
            return false
        }
    }

    func exportBundle() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        let panel = NSSavePanel()
        panel.title = "导出完整仓库备份"
        panel.nameFieldStringValue = "\(info?.name ?? "repository").bundle"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try await performOperation(kind: "bundle", title: "导出仓库备份", worktree: currentWorktree) {
                try await repository.createBundle(destination: url.path)
            }
            showToast(.success, "完整仓库备份已保存")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func restoreBundle() async {
        let open = NSOpenPanel()
        open.title = "选择仓库备份"
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.allowsMultipleSelection = false
        guard open.runModal() == .OK, let bundle = open.url else { return }
        do {
            _ = try await GitBundleService.verify(path: bundle.path)
        } catch {
            showToast(.error, "备份校验失败：\(errorMessage(error))")
            return
        }
        let save = NSSavePanel()
        save.title = "选择恢复目录与仓库名"
        save.prompt = "恢复"
        save.nameFieldStringValue = bundle.deletingPathExtension().lastPathComponent
        save.canCreateDirectories = true
        guard save.runModal() == .OK, let destination = save.url else { return }
        if FileManager.default.fileExists(atPath: destination.path) {
            let contents = (try? FileManager.default.contentsOfDirectory(atPath: destination.path)) ?? []
            if !contents.isEmpty {
                showToast(.error, "目标目录不是空目录")
                return
            }
        }
        showToast(.info, "正在从备份恢复…")
        _ = await cloneRepository(url: bundle.path, directory: destination.path, recursive: false)
    }

    func verifyBundle() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        let panel = NSOpenPanel()
        panel.title = "验证仓库备份"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try await performOperation(kind: "bundle", title: "验证仓库备份", worktree: currentWorktree) {
                try await repository.verifyBundle(path: url.path)
            }
            showToast(.success, "备份校验通过，可从该 bundle 克隆")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func exportArchive(commit: String, format: ArchiveFormat) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        let panel = NSSavePanel()
        panel.title = "导出 \(format.title) 归档"
        let shortHash = String(commit.prefix(8))
        panel.nameFieldStringValue = "\(info?.name ?? "archive")-\(shortHash).\(format.fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try await performOperation(kind: "archive", title: "导出 \(format.title) 归档", worktree: currentWorktree) {
                try await repository.exportArchive(commit: commit, format: format, destination: url.path)
            }
            showToast(.success, "归档已保存")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func exportCommitPatch(_ hash: String) async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let patch = try await performOperation(kind: "patch", title: "导出提交补丁", worktree: currentWorktree) {
                try await repository.formatPatch(commit: hash)
            }
            guard savePatch(patch, suggestedName: "\(info?.name ?? "commit")-\(String(hash.prefix(8))).patch") else { return }
            showToast(.success, "补丁已保存")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func exportWorkingTreePatch() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        do {
            let patch = try await performOperation(kind: "patch", title: "导出工作区补丁", worktree: currentWorktree) {
                try await repository.workingTreePatch()
            }
            guard savePatch(patch, suggestedName: "\(info?.name ?? "working")-working.patch") else { return }
            showToast(.success, "补丁已保存")
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    func applyPatchFromFile() async {
        guard let currentWorktree = worktree, let repository = await repository(for: currentWorktree) else { return }
        let panel = NSOpenPanel()
        panel.title = "选择补丁文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let data = try? Data(contentsOf: url), let patch = String(data: data, encoding: .utf8) else {
            showToast(.error, "无法读取补丁文件")
            return
        }
        do {
            let result = try await performOperation(kind: "patch", title: "应用补丁 \(url.lastPathComponent)", worktree: currentWorktree) {
                try await repository.applyPatch(patch)
            }
            if result.ok {
                showToast(.success, "补丁已应用到工作区")
            } else {
                showToast(.error, result.message)
            }
            await loadAll(history: false)
        } catch {
            showToast(.error, errorMessage(error))
        }
    }

    private func savePatch(_ patch: String, suggestedName: String) -> Bool {
        let panel = NSSavePanel()
        panel.title = "保存补丁"
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try patch.write(to: url, atomically: true, encoding: .utf8)
            return true
        } catch {
            showToast(.error, "保存补丁失败：\(error.localizedDescription)")
            return false
        }
    }

    func selectDirectory(title: String, defaultPath: String? = nil) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if let defaultPath {
            panel.directoryURL = URL(fileURLWithPath: defaultPath)
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    func selectFile(title: String, defaultPath: String? = nil) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        if let defaultPath {
            panel.directoryURL = URL(fileURLWithPath: defaultPath)
        }
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    func openTerminal() {
        guard let worktree else { return }
        let appName = settings.terminal == "iterm" ? "iTerm" : "Terminal"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-a", appName, worktree]
        try? process.run()
    }

    func revealInFinder() {
        guard let worktree else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: worktree)])
    }

    func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast(.info, "已复制")
    }

    func openURL(_ url: String) {
        guard let parsed = URL(string: url), let scheme = parsed.scheme, ["http", "https"].contains(scheme) else { return }
        NSWorkspace.shared.open(parsed)
    }

    func errorMessage(_ error: Error) -> String {
        if let gitError = error as? GitError {
            return gitError.errorDescription ?? error.localizedDescription
        }
        return (error as NSError).localizedDescription
    }

    var currentBranchName: String {
        info?.branch ?? (status?.detached == true ? "detached HEAD" : "—")
    }

    var allFilesCount: Int {
        status.map { $0.stagedCount + $0.unstagedCount + $0.untrackedCount } ?? 0
    }

    func status(for worktree: WorktreeInfo) -> RepoStatus? {
        statuses[worktree.path]
    }
}

extension DateFormatter {
    static let shelfDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M/d HH:mm"
        return formatter
    }()
}