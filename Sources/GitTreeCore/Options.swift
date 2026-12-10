import Foundation

public struct CommitOptions: Sendable {
    public var amend: Bool
    public var signoff: Bool
    public var sign: Bool?
    public var allowEmpty: Bool
    public var authorName: String?
    public var authorEmail: String?
    public init(amend: Bool = false, signoff: Bool = false, sign: Bool? = nil, allowEmpty: Bool = false, authorName: String? = nil, authorEmail: String? = nil) {
        self.amend = amend
        self.signoff = signoff
        self.sign = sign
        self.allowEmpty = allowEmpty
        self.authorName = authorName
        self.authorEmail = authorEmail
    }
}

public struct MergeOptions: Sendable {
    public var source: String
    public var noFF: Bool
    public var squash: Bool
    public var message: String?
    public init(source: String, noFF: Bool = false, squash: Bool = false, message: String? = nil) {
        self.source = source
        self.noFF = noFF
        self.squash = squash
        self.message = message
    }
}

public struct FetchOptions: Sendable {
    public var remote: String?
    public var all: Bool
    public var prune: Bool
    public var tags: Bool
    public init(remote: String? = nil, all: Bool = false, prune: Bool = true, tags: Bool = false) {
        self.remote = remote
        self.all = all
        self.prune = prune
        self.tags = tags
    }
}

public struct PullOptions: Sendable {
    public var remote: String?
    public var branch: String?
    public var strategy: PullStrategy
    public var autostash: Bool
    public init(remote: String? = nil, branch: String? = nil, strategy: PullStrategy = .ffOnly, autostash: Bool = false) {
        self.remote = remote
        self.branch = branch
        self.strategy = strategy
        self.autostash = autostash
    }
}

public enum ForceMode: String, Sendable {
    case none
    case withLease
}

public struct PushOptions: Sendable {
    public var remote: String?
    public var branch: String?
    public var remoteBranch: String?
    public var setUpstream: Bool
    public var force: ForceMode
    public var tags: Bool
    public var all: Bool
    public init(remote: String? = nil, branch: String? = nil, remoteBranch: String? = nil, setUpstream: Bool = false, force: ForceMode = .none, tags: Bool = false, all: Bool = false) {
        self.remote = remote
        self.branch = branch
        self.remoteBranch = remoteBranch
        self.setUpstream = setUpstream
        self.force = force
        self.tags = tags
        self.all = all
    }
}

public struct WorktreeAddOptions: Sendable {
    public var path: String
    public var branch: String
    public var createBranch: Bool
    public var startPoint: String?
    public var force: Bool
    public init(path: String, branch: String, createBranch: Bool, startPoint: String? = nil, force: Bool = false) {
        self.path = path
        self.branch = branch
        self.createBranch = createBranch
        self.startPoint = startPoint
        self.force = force
    }
}

public struct CloneRequest: Sendable {
    public var url: String
    public var directory: String
    public var recursive: Bool
    public init(url: String, directory: String, recursive: Bool = false) {
        self.url = url
        self.directory = directory
        self.recursive = recursive
    }
}

public struct TagOptions: Sendable {
    public var name: String
    public var target: String
    public var message: String?
    public var push: Bool
    public init(name: String, target: String, message: String? = nil, push: Bool = false) {
        self.name = name
        self.target = target
        self.message = message
        self.push = push
    }
}