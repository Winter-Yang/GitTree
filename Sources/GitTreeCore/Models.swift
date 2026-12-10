import Foundation

// MARK: - People and refs

public struct Person: Codable, Hashable, Sendable {
    public var name: String
    public var email: String
    public var date: Int
    public init(name: String, email: String, date: Int) {
        self.name = name
        self.email = email
        self.date = date
    }
}

public enum RefKind: String, Codable, Sendable {
    case branch
    case remote
    case tag
    case head
    case stash
    case other
}

public struct RefLabel: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(kind.rawValue):\(name)" }
    public var kind: RefKind
    public var name: String
    public var isCurrent: Bool
    public init(kind: RefKind, name: String, isCurrent: Bool = false) {
        self.kind = kind
        self.name = name
        self.isCurrent = isCurrent
    }
}

// MARK: - Repository

public struct WorktreeInfo: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public var path: String
    public var gitDir: String
    public var head: String?
    public var branch: String?
    public var bare: Bool
    public var detached: Bool
    public var locked: Bool
    public var lockReason: String?
    public var prunable: Bool
    public var prunableReason: String?
    public var isMain: Bool
    public var displayName: String
    public init(
        path: String,
        gitDir: String = "",
        head: String? = nil,
        branch: String? = nil,
        bare: Bool = false,
        detached: Bool = false,
        locked: Bool = false,
        lockReason: String? = nil,
        prunable: Bool = false,
        prunableReason: String? = nil,
        isMain: Bool = false,
        displayName: String = ""
    ) {
        self.path = path
        self.gitDir = gitDir
        self.head = head
        self.branch = branch
        self.bare = bare
        self.detached = detached
        self.locked = locked
        self.lockReason = lockReason
        self.prunable = prunable
        self.prunableReason = prunableReason
        self.isMain = isMain
        self.displayName = displayName
    }
}

public struct RemoteInfo: Identifiable, Codable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var url: String
    public var pushUrl: String?
    public var fetchRefspecs: [String]
    public var pushRefspecs: [String]
    public init(name: String, url: String, pushUrl: String? = nil, fetchRefspecs: [String] = [], pushRefspecs: [String] = []) {
        self.name = name
        self.url = url
        self.pushUrl = pushUrl
        self.fetchRefspecs = fetchRefspecs
        self.pushRefspecs = pushRefspecs
    }
}

public struct GitIdentity: Codable, Hashable, Sendable {
    public var name: String?
    public var email: String?
    public var nameSource: String
    public var emailSource: String
    public init(name: String?, email: String?, nameSource: String = "unknown", emailSource: String = "unknown") {
        self.name = name
        self.email = email
        self.nameSource = nameSource
        self.emailSource = emailSource
    }
}

public struct RepoInfo: Identifiable, Codable, Hashable, Sendable {
    public var id: String { commonDir }
    public var openPath: String
    public var root: String
    public var commonDir: String
    public var gitDir: String
    public var name: String
    public var bare: Bool
    public var worktrees: [WorktreeInfo]
    public var remotes: [RemoteInfo]
    public var identity: GitIdentity
    public var branch: String?
    public var detached: Bool
    public var unborn: Bool
    public var headOid: String?
    public var upstream: String?
    public var ahead: Int
    public var behind: Int
    public init(
        openPath: String,
        root: String,
        commonDir: String,
        gitDir: String,
        name: String,
        bare: Bool = false,
        worktrees: [WorktreeInfo] = [],
        remotes: [RemoteInfo] = [],
        identity: GitIdentity = GitIdentity(name: nil, email: nil),
        branch: String? = nil,
        detached: Bool = false,
        unborn: Bool = false,
        headOid: String? = nil,
        upstream: String? = nil,
        ahead: Int = 0,
        behind: Int = 0
    ) {
        self.openPath = openPath
        self.root = root
        self.commonDir = commonDir
        self.gitDir = gitDir
        self.name = name
        self.bare = bare
        self.worktrees = worktrees
        self.remotes = remotes
        self.identity = identity
        self.branch = branch
        self.detached = detached
        self.unborn = unborn
        self.headOid = headOid
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
    }
}

// MARK: - Status

public enum FileStatusKind: String, Codable, Sendable {
    case ordinary
    case renamed
    case unmerged
    case untracked
    case ignored
}

public struct StatusFile: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public var path: String
    public var origPath: String?
    public var kind: FileStatusKind
    public var index: String
    public var worktree: String
    public var staged: Bool
    public var unstaged: Bool
    public var untracked: Bool
    public var conflicted: Bool
    public var additions: Int
    public var deletions: Int
    public var binary: Bool
    public var submodule: Bool
    public init(
        path: String,
        origPath: String? = nil,
        kind: FileStatusKind,
        index: String = ".",
        worktree: String = ".",
        staged: Bool = false,
        unstaged: Bool = false,
        untracked: Bool = false,
        conflicted: Bool = false,
        additions: Int = 0,
        deletions: Int = 0,
        binary: Bool = false,
        submodule: Bool = false
    ) {
        self.path = path
        self.origPath = origPath
        self.kind = kind
        self.index = index
        self.worktree = worktree
        self.staged = staged
        self.unstaged = unstaged
        self.untracked = untracked
        self.conflicted = conflicted
        self.additions = additions
        self.deletions = deletions
        self.binary = binary
        self.submodule = submodule
    }

    public var displayStatus: String {
        if conflicted { return "U" }
        if untracked { return "?" }
        let code = staged ? index : worktree
        return code == "." ? "M" : code
    }
}

public enum RepoOperationType: String, Codable, Sendable {
    case merge
    case rebase
    case cherryPick = "cherry-pick"
    case revert
    case am
    case bisect

    public var title: String {
        switch self {
        case .merge: return "合并"
        case .rebase: return "变基"
        case .cherryPick: return "拣选"
        case .revert: return "还原"
        case .am: return "应用补丁"
        case .bisect: return "二分查找"
        }
    }
}

public struct RepoOperation: Codable, Hashable, Sendable {
    public var type: RepoOperationType
    public var detail: String?
    public var canContinue: Bool
    public var canAbort: Bool
    public var canSkip: Bool
    public var conflicts: Int
    public init(type: RepoOperationType, detail: String? = nil, canContinue: Bool, canAbort: Bool, canSkip: Bool, conflicts: Int) {
        self.type = type
        self.detail = detail
        self.canContinue = canContinue
        self.canAbort = canAbort
        self.canSkip = canSkip
        self.conflicts = conflicts
    }
}

public struct RepoStatus: Codable, Sendable {
    public var worktree: String
    public var branch: String?
    public var detached: Bool
    public var headOid: String?
    public var unborn: Bool
    public var upstream: String?
    public var ahead: Int
    public var behind: Int
    public var files: [StatusFile]
    public var operation: RepoOperation?
    public var mergeMessage: String?
    public var rebaseStep: String?
    public var stashCount: Int
    public init(
        worktree: String,
        branch: String? = nil,
        detached: Bool = false,
        headOid: String? = nil,
        unborn: Bool = false,
        upstream: String? = nil,
        ahead: Int = 0,
        behind: Int = 0,
        files: [StatusFile] = [],
        operation: RepoOperation? = nil,
        mergeMessage: String? = nil,
        rebaseStep: String? = nil,
        stashCount: Int = 0
    ) {
        self.worktree = worktree
        self.branch = branch
        self.detached = detached
        self.headOid = headOid
        self.unborn = unborn
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
        self.files = files
        self.operation = operation
        self.mergeMessage = mergeMessage
        self.rebaseStep = rebaseStep
        self.stashCount = stashCount
    }

    public var stagedFiles: [StatusFile] { files.filter { $0.staged && !$0.conflicted } }
    public var unstagedFiles: [StatusFile] { files.filter { $0.unstaged && !$0.untracked && !$0.conflicted } }
    public var untrackedFiles: [StatusFile] { files.filter { $0.untracked } }
    public var conflictedFiles: [StatusFile] { files.filter { $0.conflicted } }
    public var stagedCount: Int { stagedFiles.count }
    public var unstagedCount: Int { unstagedFiles.count }
    public var untrackedCount: Int { untrackedFiles.count }
    public var conflictCount: Int { conflictedFiles.count }
    public var isClean: Bool { files.filter { $0.kind != .ignored }.isEmpty }
}

// MARK: - Commits

public struct CommitSummary: Identifiable, Codable, Hashable, Sendable {
    public var id: String { hash }
    public var hash: String
    public var parents: [String]
    public var subject: String
    public var author: Person
    public var committer: Person
    public var refs: [RefLabel]
    public var signatureStatus: String?
    public var signatureSigner: String?
    public var isMerge: Bool
    public var shortHash: String { String(hash.prefix(8)) }
    public init(hash: String, parents: [String], subject: String, author: Person, committer: Person, refs: [RefLabel], signatureStatus: String? = nil, signatureSigner: String? = nil) {
        self.hash = hash
        self.parents = parents
        self.subject = subject
        self.author = author
        self.committer = committer
        self.refs = refs
        self.signatureStatus = signatureStatus
        self.signatureSigner = signatureSigner
        self.isMerge = parents.count > 1
    }
}

public struct ChangedFile: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public var path: String
    public var origPath: String?
    public var status: String
    public var additions: Int
    public var deletions: Int
    public var binary: Bool
    public var submodule: Bool
    public init(path: String, origPath: String? = nil, status: String, additions: Int = 0, deletions: Int = 0, binary: Bool = false, submodule: Bool = false) {
        self.path = path
        self.origPath = origPath
        self.status = status
        self.additions = additions
        self.deletions = deletions
        self.binary = binary
        self.submodule = submodule
    }
}

public struct CommitDetail: Identifiable, Codable, Sendable {
    public var id: String { hash }
    public var hash: String
    public var parents: [String]
    public var subject: String
    public var body: String
    public var author: Person
    public var committer: Person
    public var refs: [RefLabel]
    public var files: [ChangedFile]
    public var totalAdditions: Int
    public var totalDeletions: Int
    public var signatureStatus: String?
    public var signatureSigner: String?
    public var isMerge: Bool { parents.count > 1 }
    public var shortHash: String { String(hash.prefix(8)) }
}

// MARK: - Rebase

public enum RebaseAction: String, Codable, CaseIterable, Sendable {
    case pick
    case reword
    case squash
    case fixup
    case drop

    public var title: String {
        switch self {
        case .pick: return "保留"
        case .reword: return "修改说明"
        case .squash: return "合并"
        case .fixup: return "修正合并"
        case .drop: return "删除"
        }
    }

    public var command: String { rawValue }
}

public struct RebaseTodoItem: Codable, Hashable, Sendable {
    public var action: RebaseAction
    public var hash: String
    public var subject: String
    public var newMessage: String?
    public init(action: RebaseAction, hash: String, subject: String, newMessage: String? = nil) {
        self.action = action
        self.hash = hash
        self.subject = subject
        self.newMessage = newMessage
    }
}

public struct RebasePreparation: Sendable {
    public var base: String?
    public var baseLabel: String
    public var commits: [CommitSummary]
    public init(base: String?, baseLabel: String, commits: [CommitSummary]) {
        self.base = base
        self.baseLabel = baseLabel
        self.commits = commits
    }
}

// MARK: - Branches, tags, stashes

public struct BranchInfo: Identifiable, Codable, Hashable, Sendable {
    public var id: String { fullName }
    public var name: String
    public var fullName: String
    public var isRemote: Bool
    public var oid: String
    public var isCurrent: Bool
    public var upstream: String?
    public var ahead: Int
    public var behind: Int
    public var subject: String
    public var authorName: String
    public var date: Int
    public var worktreePath: String?
    public var remoteName: String?
    public var gone: Bool
    public init(name: String, fullName: String, isRemote: Bool, oid: String, isCurrent: Bool, upstream: String? = nil, ahead: Int = 0, behind: Int = 0, subject: String = "", authorName: String = "", date: Int = 0, worktreePath: String? = nil, remoteName: String? = nil, gone: Bool = false) {
        self.name = name
        self.fullName = fullName
        self.isRemote = isRemote
        self.oid = oid
        self.isCurrent = isCurrent
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
        self.subject = subject
        self.authorName = authorName
        self.date = date
        self.worktreePath = worktreePath
        self.remoteName = remoteName
        self.gone = gone
    }
}

public struct TagInfo: Identifiable, Codable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var oid: String
    public var targetOid: String
    public var annotated: Bool
    public var subject: String
    public var tagger: String?
    public var date: Int?
    public init(name: String, oid: String, targetOid: String, annotated: Bool, subject: String, tagger: String? = nil, date: Int? = nil) {
        self.name = name
        self.oid = oid
        self.targetOid = targetOid
        self.annotated = annotated
        self.subject = subject
        self.tagger = tagger
        self.date = date
    }
}

public struct StashEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: String { selector }
    public var selector: String
    public var oid: String
    public var message: String
    public var date: Int
    public var branch: String?
    public init(selector: String, oid: String, message: String, date: Int, branch: String? = nil) {
        self.selector = selector
        self.oid = oid
        self.message = message
        self.date = date
        self.branch = branch
    }

    public var displayMessage: String {
        guard message.hasPrefix("On "), let range = message.range(of: ": ") else { return message }
        let text = String(message[range.upperBound...])
        return text.isEmpty ? message : text
    }
}

// MARK: - Hooks

public struct HookInfo: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var path: String
    public var executable: Bool
    public var hasSample: Bool
    public var modified: Date?
    public init(name: String, path: String, executable: Bool, hasSample: Bool, modified: Date?) {
        self.name = name
        self.path = path
        self.executable = executable
        self.hasSample = hasSample
        self.modified = modified
    }
}

// MARK: - Git LFS

public struct LFSPattern: Identifiable, Hashable, Sendable {
    public var id: String { pattern }
    public var pattern: String
    public var source: String
    public init(pattern: String, source: String = ".gitattributes") {
        self.pattern = pattern
        self.source = source
    }
}

public struct LFSFile: Identifiable, Hashable, Sendable {
    public var id: String { path }
    public var oid: String
    public var path: String
    public var size: String
    public init(oid: String, path: String, size: String) {
        self.oid = oid
        self.path = path
        self.size = size
    }
}

public struct LFSLock: Identifiable, Hashable, Sendable {
    public var id: String
    public var path: String
    public var owner: String
    public var lockedAt: String
    public init(id: String, path: String, owner: String, lockedAt: String) {
        self.id = id
        self.path = path
        self.owner = owner
        self.lockedAt = lockedAt
    }
}

public struct LFSStatus: Sendable {
    public var installed: Bool
    public var version: String?
    public var initialized: Bool
    public var patterns: [LFSPattern]
    public var excludedPatterns: [LFSPattern]
    public var files: [LFSFile]
    public init(installed: Bool, version: String?, initialized: Bool, patterns: [LFSPattern], excludedPatterns: [LFSPattern] = [], files: [LFSFile]) {
        self.installed = installed
        self.version = version
        self.initialized = initialized
        self.patterns = patterns
        self.excludedPatterns = excludedPatterns
        self.files = files
    }
}

// MARK: - Reflog

public struct ReflogEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: String { selector }
    public var index: Int
    public var selector: String
    public var hash: String
    public var shortHash: String
    public var action: String
    public var author: String
    public var email: String
    public var date: Int
    public init(index: Int, selector: String, hash: String, shortHash: String, action: String, author: String, email: String, date: Int) {
        self.index = index
        self.selector = selector
        self.hash = hash
        self.shortHash = shortHash
        self.action = action
        self.author = author
        self.email = email
        self.date = date
    }
}

// MARK: - Reset

public enum ResetMode: String, Codable, CaseIterable, Sendable {
    case soft
    case mixed
    case hard

    public var title: String {
        switch self {
        case .soft: return "软重置"
        case .mixed: return "混合重置"
        case .hard: return "硬重置"
        }
    }

    public var detail: String {
        switch self {
        case .soft: return "只移动 HEAD，保留暂存区和工作区"
        case .mixed: return "移动 HEAD 并重置暂存区，保留工作区"
        case .hard: return "移动 HEAD，重置暂存区和工作区，丢弃未提交更改"
        }
    }
}

// MARK: - Diff

public enum DiffLineType: String, Codable, Sendable {
    case context
    case add
    case delete
    case noNewline
}

public struct DiffLine: Identifiable, Codable, Sendable, Hashable {
    public var id: String
    public var type: DiffLineType
    public var content: String
    public var oldLine: Int?
    public var newLine: Int?
    public init(id: String, type: DiffLineType, content: String, oldLine: Int? = nil, newLine: Int? = nil) {
        self.id = id
        self.type = type
        self.content = content
        self.oldLine = oldLine
        self.newLine = newLine
    }
}

public struct ConflictVersions: Sendable {
    public var base: Data?
    public var ours: Data?
    public var theirs: Data?
    public init(base: Data?, ours: Data?, theirs: Data?) {
        self.base = base
        self.ours = ours
        self.theirs = theirs
    }
}

public struct LineSelection: Hashable, Sendable {
    public var hunkIndex: Int
    public var lineIndex: Int
    public init(hunkIndex: Int, lineIndex: Int) {
        self.hunkIndex = hunkIndex
        self.lineIndex = lineIndex
    }
}

public struct DiffHunk: Identifiable, Codable, Sendable, Hashable {
    public var id: String
    public var header: String
    public var oldStart: Int
    public var oldLines: Int
    public var newStart: Int
    public var newLines: Int
    public var lines: [DiffLine]
    public init(id: String, header: String, oldStart: Int, oldLines: Int, newStart: Int, newLines: Int, lines: [DiffLine]) {
        self.id = id
        self.header = header
        self.oldStart = oldStart
        self.oldLines = oldLines
        self.newStart = newStart
        self.newLines = newLines
        self.lines = lines
    }
}

public struct FileDiff: Identifiable, Codable, Sendable {
    public var id: String { path }
    public var path: String
    public var oldPath: String?
    public var status: String
    public var binary: Bool
    public var large: Bool
    public var tooLarge: Bool
    public var message: String?
    public var oldLabel: String
    public var newLabel: String
    public var hunks: [DiffHunk]
    public var additions: Int
    public var deletions: Int
    public var language: String?
    public var oldImage: Data?
    public var newImage: Data?
    public var imageMime: String?
    public init(path: String, oldPath: String? = nil, status: String, binary: Bool = false, large: Bool = false, tooLarge: Bool = false, message: String? = nil, oldLabel: String, newLabel: String, hunks: [DiffHunk] = [], additions: Int = 0, deletions: Int = 0, language: String? = nil, oldImage: Data? = nil, newImage: Data? = nil, imageMime: String? = nil) {
        self.path = path
        self.oldPath = oldPath
        self.status = status
        self.binary = binary
        self.large = large
        self.tooLarge = tooLarge
        self.message = message
        self.oldLabel = oldLabel
        self.newLabel = newLabel
        self.hunks = hunks
        self.additions = additions
        self.deletions = deletions
        self.language = language
        self.oldImage = oldImage
        self.newImage = newImage
        self.imageMime = imageMime
    }
}

public enum DiffMode: String, Codable, CaseIterable, Sendable {
    case split
    case unified
    public var title: String { self == .split ? "并排" : "统一" }
}

// MARK: - Shelf

public struct ShelfRecord: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var repoID: String
    public var worktree: String
    public var title: String
    public var message: String
    public var createdAt: Date
    public var oid: String
    public var branch: String?
    public var fileCount: Int
    public var selector: String { "refs/gittree/shelves/\(id)" }
    public init(id: String, repoID: String, worktree: String, title: String, message: String, createdAt: Date = Date(), oid: String, branch: String? = nil, fileCount: Int) {
        self.id = id
        self.repoID = repoID
        self.worktree = worktree
        self.title = title
        self.message = message
        self.createdAt = createdAt
        self.oid = oid
        self.branch = branch
        self.fileCount = fileCount
    }
}

// MARK: - Submodules

public struct SubmoduleInfo: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public var path: String
    public var url: String
    public var head: String?
    public var status: String
    public init(path: String, url: String, head: String?, status: String) {
        self.path = path
        self.url = url
        self.head = head
        self.status = status
    }
    public var isInitialized: Bool { status != "uninitialized" }
    public var displayStatus: String {
        switch status {
        case "uninitialized": return "未初始化"
        case "modified": return "有更新"
        case "conflict": return "冲突"
        default: return "已同步"
        }
    }
}

// MARK: - Blame

public struct BlameLine: Identifiable, Codable, Hashable, Sendable {
    public var id: Int { finalLine }
    public var finalLine: Int
    public var originalLine: Int
    public var commit: String
    public var author: String
    public var authorEmail: String
    public var authorTime: Int
    public var summary: String
    public var filename: String
    public var content: String
    public var isBoundary: Bool
    public init(finalLine: Int, originalLine: Int, commit: String, author: String, authorEmail: String, authorTime: Int, summary: String, filename: String, content: String, isBoundary: Bool = false) {
        self.finalLine = finalLine
        self.originalLine = originalLine
        self.commit = commit
        self.author = author
        self.authorEmail = authorEmail
        self.authorTime = authorTime
        self.summary = summary
        self.filename = filename
        self.content = content
        self.isBoundary = isBoundary
    }
}

// MARK: - Config

public struct ConfigEntry: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(scope):\(key):\(value)" }
    public var key: String
    public var value: String
    public var scope: String
    public init(key: String, value: String, scope: String) {
        self.key = key
        self.value = value
        self.scope = scope
    }
}

public enum PullStrategy: String, Codable, CaseIterable, Sendable {
    case ffOnly = "ff-only"
    case merge
    case rebase
    public var title: String {
        switch self {
        case .ffOnly: return "仅快进"
        case .merge: return "合并"
        case .rebase: return "变基"
        }
    }
}

public struct RepoConfigPaths: Codable, Sendable {
    public var commonDir: String
    public var configPath: String
    public var globalPath: String
    public init(commonDir: String, configPath: String, globalPath: String) {
        self.commonDir = commonDir
        self.configPath = configPath
        self.globalPath = globalPath
    }
}

public struct RepoConfig: Codable, Sendable {
    public var local: [ConfigEntry]
    public var global: [ConfigEntry]
    public var path: RepoConfigPaths
    public var user: GitIdentity
    public var pullStrategy: PullStrategy?
    public var commitTemplate: String?
}

// MARK: - Actions

public struct OperationResult: Codable, Sendable {
    public var ok: Bool
    public var message: String
    public var output: String
    public init(ok: Bool, message: String, output: String = "") {
        self.ok = ok
        self.message = message
        self.output = output
    }
}

public struct LogQuery: Sendable {
    public var worktree: String
    public var scope: String
    public var limit: Int
    public var skip: Int
    public var search: String?
    public var author: String?
    public var since: Date?
    public var until: Date?
    public var path: String?
    public init(worktree: String, scope: String = "head", limit: Int = 250, skip: Int = 0, search: String? = nil, author: String? = nil, since: Date? = nil, until: Date? = nil, path: String? = nil) {
        self.worktree = worktree
        self.scope = scope
        self.limit = limit
        self.skip = skip
        self.search = search
        self.author = author
        self.since = since
        self.until = until
        self.path = path
    }
}

public struct LogPage: Sendable {
    public var commits: [CommitSummary]
    public var hasMore: Bool
}

public struct RepoDiffOptions: Sendable {
    public var worktree: String
    public var path: String
    public var staged: Bool
    public var commit: String?
    public var parent: String?
    public var ignoreWhitespace: Bool
    public var contextLines: Int
    public var untracked: Bool
    public init(worktree: String, path: String, staged: Bool = false, commit: String? = nil, parent: String? = nil, ignoreWhitespace: Bool = false, contextLines: Int = 3, untracked: Bool = false) {
        self.worktree = worktree
        self.path = path
        self.staged = staged
        self.commit = commit
        self.parent = parent
        self.ignoreWhitespace = ignoreWhitespace
        self.contextLines = contextLines
        self.untracked = untracked
    }
}

// MARK: - Operations / tasks

public enum TaskState: String, Codable, Sendable {
    case queued
    case running
    case success
    case failure
    case cancelled
}

public struct OperationTask: Identifiable, Codable, Sendable {
    public var id: String
    public var kind: String
    public var title: String
    public var worktree: String?
    public var state: TaskState
    public var detail: String?
    public var error: String?
    public var startedAt: Date?
    public var endedAt: Date?
    public init(id: String = UUID().uuidString, kind: String, title: String, worktree: String? = nil, state: TaskState = .queued, detail: String? = nil, error: String? = nil, startedAt: Date? = nil, endedAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.worktree = worktree
        self.state = state
        self.detail = detail
        self.error = error
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

// MARK: - Settings and persisted state

public enum ThemePreference: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
    public var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public struct CustomAction: Identifiable, Codable, Sendable {
    public var id: String
    public var name: String
    public var command: String
    public var args: String
    public var cwd: String
    public var confirm: Bool
    public init(id: String = UUID().uuidString, name: String, command: String, args: String = "", cwd: String = "", confirm: Bool = true) {
        self.id = id
        self.name = name
        self.command = command
        self.args = args
        self.cwd = cwd
        self.confirm = confirm
    }
}

public struct AppSettings: Codable, Sendable {
    public var gitPath: String?
    public var terminal: String
    public var theme: ThemePreference
    public var defaultProjectDir: String?
    public var diffMode: DiffMode
    public var contextLines: Int
    public var ignoreWhitespace: Bool
    public var autoRefresh: Bool
    public var fetchOnOpen: Bool
    public var backgroundFetch: Bool
    public var backgroundFetchInterval: Int
    public var confirmDestructive: Bool
    public var restoreWindow: Bool
    public var showAvatars: Bool
    public var suggestBookmarks: Bool
    public var language: String
    public var timeFormat: String
    public var commitSummaryLimit: Int
    public var spellCheck: Bool
    public var writeGlobalGitConfig: Bool
    public var userName: String
    public var userEmail: String
    public var useAppIdentity: Bool
    public var pullStrategy: PullStrategy
    public var externalDiffTool: String?
    public var mergeTool: String?
    public var sshKeyPath: String?
    public var sshAskPassEnabled: Bool?
    public var defaultAccounts: [String: String]?
    public var checkUpdates: Bool
    public var updateChannel: String
    public var customActions: [CustomAction]

    public init() {
        gitPath = nil
        terminal = "terminal"
        theme = .system
        defaultProjectDir = nil
        diffMode = .split
        contextLines = 3
        ignoreWhitespace = false
        autoRefresh = true
        fetchOnOpen = false
        backgroundFetch = false
        backgroundFetchInterval = 5
        confirmDestructive = true
        restoreWindow = true
        showAvatars = false
        suggestBookmarks = true
        language = "zh-CN"
        timeFormat = "relative"
        commitSummaryLimit = 72
        spellCheck = true
        writeGlobalGitConfig = false
        userName = ""
        userEmail = ""
        useAppIdentity = false
        pullStrategy = .ffOnly
        externalDiffTool = nil
        mergeTool = nil
        sshKeyPath = nil
        sshAskPassEnabled = true
        defaultAccounts = [:]
        checkUpdates = true
        updateChannel = "stable"
        customActions = []
    }

    public init(from decoder: Decoder) throws {
        let defaults = AppSettings()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        gitPath = try container.decodeIfPresent(String.self, forKey: .gitPath)
        terminal = try container.decodeIfPresent(String.self, forKey: .terminal) ?? defaults.terminal
        theme = try container.decodeIfPresent(ThemePreference.self, forKey: .theme) ?? defaults.theme
        defaultProjectDir = try container.decodeIfPresent(String.self, forKey: .defaultProjectDir)
        diffMode = try container.decodeIfPresent(DiffMode.self, forKey: .diffMode) ?? defaults.diffMode
        contextLines = try container.decodeIfPresent(Int.self, forKey: .contextLines) ?? defaults.contextLines
        ignoreWhitespace = try container.decodeIfPresent(Bool.self, forKey: .ignoreWhitespace) ?? defaults.ignoreWhitespace
        autoRefresh = try container.decodeIfPresent(Bool.self, forKey: .autoRefresh) ?? defaults.autoRefresh
        fetchOnOpen = try container.decodeIfPresent(Bool.self, forKey: .fetchOnOpen) ?? defaults.fetchOnOpen
        backgroundFetch = try container.decodeIfPresent(Bool.self, forKey: .backgroundFetch) ?? defaults.backgroundFetch
        backgroundFetchInterval = try container.decodeIfPresent(Int.self, forKey: .backgroundFetchInterval) ?? defaults.backgroundFetchInterval
        confirmDestructive = try container.decodeIfPresent(Bool.self, forKey: .confirmDestructive) ?? defaults.confirmDestructive
        restoreWindow = try container.decodeIfPresent(Bool.self, forKey: .restoreWindow) ?? defaults.restoreWindow
        showAvatars = try container.decodeIfPresent(Bool.self, forKey: .showAvatars) ?? defaults.showAvatars
        suggestBookmarks = try container.decodeIfPresent(Bool.self, forKey: .suggestBookmarks) ?? defaults.suggestBookmarks
        language = try container.decodeIfPresent(String.self, forKey: .language) ?? defaults.language
        timeFormat = try container.decodeIfPresent(String.self, forKey: .timeFormat) ?? defaults.timeFormat
        commitSummaryLimit = try container.decodeIfPresent(Int.self, forKey: .commitSummaryLimit) ?? defaults.commitSummaryLimit
        spellCheck = try container.decodeIfPresent(Bool.self, forKey: .spellCheck) ?? defaults.spellCheck
        writeGlobalGitConfig = try container.decodeIfPresent(Bool.self, forKey: .writeGlobalGitConfig) ?? defaults.writeGlobalGitConfig
        userName = try container.decodeIfPresent(String.self, forKey: .userName) ?? defaults.userName
        userEmail = try container.decodeIfPresent(String.self, forKey: .userEmail) ?? defaults.userEmail
        useAppIdentity = try container.decodeIfPresent(Bool.self, forKey: .useAppIdentity) ?? defaults.useAppIdentity
        pullStrategy = try container.decodeIfPresent(PullStrategy.self, forKey: .pullStrategy) ?? defaults.pullStrategy
        externalDiffTool = try container.decodeIfPresent(String.self, forKey: .externalDiffTool)
        mergeTool = try container.decodeIfPresent(String.self, forKey: .mergeTool)
        checkUpdates = try container.decodeIfPresent(Bool.self, forKey: .checkUpdates) ?? defaults.checkUpdates
        updateChannel = try container.decodeIfPresent(String.self, forKey: .updateChannel) ?? defaults.updateChannel
        customActions = try container.decodeIfPresent([CustomAction].self, forKey: .customActions) ?? []
    }
}

public struct BookmarkGroup: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var createdAt: Date
    public init(id: String = UUID().uuidString, name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

public struct Bookmark: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public var path: String
    public var name: String
    public var addedAt: Date
    public var lastOpenedAt: Date?
    public var missing: Bool
    public var groupID: String?
    public init(path: String, name: String, addedAt: Date = Date(), lastOpenedAt: Date? = nil, missing: Bool = false, groupID: String? = nil) {
        self.path = path
        self.name = name
        self.addedAt = addedAt
        self.lastOpenedAt = lastOpenedAt
        self.missing = missing
        self.groupID = groupID
    }
}

public struct RecentProject: Identifiable, Codable, Hashable, Sendable {
    public var id: String { path }
    public var path: String
    public var name: String
    public var openedAt: Date
    public init(path: String, name: String, openedAt: Date = Date()) {
        self.path = path
        self.name = name
        self.openedAt = openedAt
    }
}

public struct CredentialAccount: Identifiable, Codable, Hashable, Sendable {
    public var id: String { "\(host)|\(username)" }
    public var host: String
    public var username: String
    public var createdAt: Date
    public init(host: String, username: String, createdAt: Date = Date()) {
        self.host = host
        self.username = username
        self.createdAt = createdAt
    }
}

public struct PersistedState: Codable, Sendable {
    public var settings: AppSettings
    public var bookmarks: [Bookmark]
    public var bookmarkGroups: [BookmarkGroup]
    public var recent: [RecentProject]
    public var openProjects: [String]
    public var activeProject: String?
    public var operationLog: [OperationTask]
    public var drafts: [String: String]
    public var recentCommitMessages: [String]
    public var shelves: [ShelfRecord]
    public var accounts: [CredentialAccount]
    public var worktreeAliases: [String: String]
    public var windowFrame: WindowFrame?

    public init() {
        settings = AppSettings()
        bookmarks = []
        bookmarkGroups = []
        recent = []
        openProjects = []
        activeProject = nil
        operationLog = []
        drafts = [:]
        recentCommitMessages = []
        shelves = []
        accounts = []
        worktreeAliases = [:]
        windowFrame = nil
    }

    public init(from decoder: Decoder) throws {
        let defaults = PersistedState()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        settings = try container.decodeIfPresent(AppSettings.self, forKey: .settings) ?? defaults.settings
        bookmarks = try container.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        bookmarkGroups = try container.decodeIfPresent([BookmarkGroup].self, forKey: .bookmarkGroups) ?? []
        recent = try container.decodeIfPresent([RecentProject].self, forKey: .recent) ?? []
        openProjects = try container.decodeIfPresent([String].self, forKey: .openProjects) ?? []
        activeProject = try container.decodeIfPresent(String.self, forKey: .activeProject)
        operationLog = try container.decodeIfPresent([OperationTask].self, forKey: .operationLog) ?? []
        drafts = try container.decodeIfPresent([String: String].self, forKey: .drafts) ?? [:]
        recentCommitMessages = try container.decodeIfPresent([String].self, forKey: .recentCommitMessages) ?? []
        shelves = try container.decodeIfPresent([ShelfRecord].self, forKey: .shelves) ?? []
        accounts = try container.decodeIfPresent([CredentialAccount].self, forKey: .accounts) ?? []
        worktreeAliases = try container.decodeIfPresent([String: String].self, forKey: .worktreeAliases) ?? [:]
        windowFrame = try container.decodeIfPresent(WindowFrame.self, forKey: .windowFrame)
    }
}

public struct WindowFrame: Codable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var maximized: Bool
    public init(x: Double, y: Double, width: Double, height: Double, maximized: Bool = false) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
        self.maximized = maximized
    }
}