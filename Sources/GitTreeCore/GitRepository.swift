import Foundation

public final class GitRepository: @unchecked Sendable {
    public let worktree: String
    public let commonDir: String
    public let gitDir: String
    public let bare: Bool

    public init(worktree: String, commonDir: String, gitDir: String, bare: Bool) {
        self.worktree = worktree
        self.commonDir = commonDir
        self.gitDir = gitDir
        self.bare = bare
    }

    private var runner: GitRunner { GitRunner.shared }

    @discardableResult
    public func run(_ arguments: [String], input: Data? = nil, environment: [String: String] = [:], timeout: TimeInterval? = nil) async throws -> GitResult {
        try await runner.run(arguments, cwd: worktree, input: input, extraEnvironment: environment, timeout: timeout)
    }

    @discardableResult
    public func runChecked(_ arguments: [String], input: Data? = nil, environment: [String: String] = [:], timeout: TimeInterval? = nil) async throws -> GitResult {
        try await runner.runChecked(arguments, cwd: worktree, input: input, extraEnvironment: environment, timeout: timeout)
    }

    public func runText(_ arguments: [String], environment: [String: String] = [:]) async throws -> String {
        try await runner.runText(arguments, cwd: worktree, extraEnvironment: environment)
    }

    private static func canonical(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    private static func trimNewline(_ value: String) -> String {
        value.hasSuffix("\n") ? String(value.dropLast()) : value
    }

    // MARK: - Opening

    public struct Detection {
        public var isRepo: Bool
        public var root: String?
        public var bare: Bool
    }

    public static func detect(path: String) async -> Detection {
        let target = canonical(path)
        guard let result = try? await GitRunner.shared.run(
            ["-C", target, "rev-parse", "--is-inside-work-tree", "--is-bare-repository"],
            cwd: target
        ) else {
            return Detection(isRepo: false, root: nil, bare: false)
        }
        guard result.exitCode == 0 else { return Detection(isRepo: false, root: nil, bare: false) }
        let lines = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        if lines.first == "true" {
            if let top = try? await GitRunner.shared.run(["-C", target, "rev-parse", "--show-toplevel"], cwd: target),
               top.exitCode == 0 {
                return Detection(isRepo: true, root: trimNewline(top.stdoutText), bare: false)
            }
            return Detection(isRepo: true, root: target, bare: false)
        }
        if lines.contains("true") {
            return Detection(isRepo: true, root: target, bare: true)
        }
        return Detection(isRepo: false, root: nil, bare: false)
    }

    public static func open(path: String) async throws -> (repository: GitRepository, info: RepoInfo) {
        let detection = await detect(path: path)
        guard detection.isRepo, let rootPath = detection.root else {
            throw GitError.message("\(path) 不是一个 Git 仓库")
        }
        let base = canonical(rootPath)
        let commonResult = try await GitRunner.shared.run(
            ["-C", base, "rev-parse", "--path-format=absolute", "--git-common-dir"],
            cwd: base
        )
        guard commonResult.exitCode == 0 else {
            throw GitError.commandFailed(command: "git rev-parse --git-common-dir", code: commonResult.exitCode, stderr: commonResult.stderr)
        }
        let commonDir = canonical(trimNewline(commonResult.stdoutText))
        var worktree = base
        var gitDir = commonDir
        let bare = detection.bare
        if !bare {
            let gitDirResult = try await GitRunner.shared.run(
                ["-C", base, "rev-parse", "--path-format=absolute", "--absolute-git-dir"],
                cwd: base
            )
            if gitDirResult.exitCode == 0 {
                gitDir = canonical(trimNewline(gitDirResult.stdoutText))
            }
            worktree = canonical(base)
        } else {
            worktree = commonDir
        }
        let repository = GitRepository(worktree: worktree, commonDir: commonDir, gitDir: gitDir, bare: bare)
        let info = try await repository.loadInfo()
        return (repository, info)
    }

    // MARK: - Info

    public func loadInfo() async throws -> RepoInfo {
        var worktrees = try await listWorktrees()
        for index in worktrees.indices {
            let path = worktrees[index].path
            if let result = try? await GitRunner.shared.run(
                ["-C", path, "rev-parse", "--path-format=absolute", "--absolute-git-dir"],
                cwd: path
            ), result.exitCode == 0 {
                worktrees[index].gitDir = Self.canonical(Self.trimNewline(result.stdoutText))
            }
        }
        let remotes = await readRemotes()
        let identity = await readIdentity()
        let branchResult = try? await run(["branch", "--show-current"])
        let branch = branchResult.map { Self.trimNewline($0.stdoutText) } ?? ""
        let headResult = try? await run(["rev-parse", "--verify", "HEAD"])
        var headOid: String? = nil
        if let headResult, headResult.exitCode == 0 {
            headOid = Self.trimNewline(headResult.stdoutText)
        }
        let upstreamResult = try? await run(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"])
        var upstream: String? = nil
        if let upstreamResult, upstreamResult.exitCode == 0 {
            upstream = Self.trimNewline(upstreamResult.stdoutText)
        }
        var ahead = 0
        var behind = 0
        if let upstream {
            if let countResult = try? await run(["rev-list", "--left-right", "--count", "HEAD...\(upstream)"]), countResult.exitCode == 0 {
                let parts = countResult.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { $0 == "\t" || $0 == " " })
                if parts.count >= 2 {
                    ahead = Int(parts[0]) ?? 0
                    behind = Int(parts[1]) ?? 0
                }
            }
        }
        let main = worktrees.first
        let root = bare ? commonDir : (main?.path ?? worktree)
        let name = URL(fileURLWithPath: bare ? commonDir : root).lastPathComponent.replacingOccurrences(of: ".git", with: "")
        return RepoInfo(
            openPath: worktree,
            root: root,
            commonDir: commonDir,
            gitDir: gitDir,
            name: name,
            bare: bare,
            worktrees: worktrees,
            remotes: remotes,
            identity: identity,
            branch: branch.isEmpty ? nil : branch,
            detached: branch.isEmpty && headOid != nil,
            unborn: headOid == nil,
            headOid: headOid,
            upstream: upstream,
            ahead: ahead,
            behind: behind
        )
    }

    public func listWorktrees() async throws -> [WorktreeInfo] {
        let result = try await run(["worktree", "list", "--porcelain", "-z"])
        var worktrees = GitParser.parseWorktrees(result.stdout)
        for index in worktrees.indices {
            worktrees[index].path = Self.canonical(worktrees[index].path)
            let url = URL(fileURLWithPath: worktrees[index].path)
            if worktrees[index].isMain {
                worktrees[index].displayName = "主工作区"
            } else {
                worktrees[index].displayName = worktrees[index].path.isEmpty ? "worktree" : url.lastPathComponent
            }
        }
        return worktrees
    }

    public func readRemotes() async -> [RemoteInfo] {
        guard let namesResult = try? await run(["remote"]), namesResult.exitCode == 0 else { return [] }
        let names = namesResult.stdoutText.components(separatedBy: "\n").filter { !$0.isEmpty }
        var remotes: [RemoteInfo] = []
        for name in names {
            let urls = await configValues("remote.\(name).url")
            let pushUrls = await configValues("remote.\(name).pushurl")
            let fetchRefspecs = await configValues("remote.\(name).fetch")
            let pushRefspecs = await configValues("remote.\(name).push")
            remotes.append(RemoteInfo(
                name: name,
                url: urls.first ?? "",
                pushUrl: pushUrls.first,
                fetchRefspecs: fetchRefspecs,
                pushRefspecs: pushRefspecs
            ))
        }
        return remotes
    }

    private func configValues(_ key: String) async -> [String] {
        guard let result = try? await run(["config", "--get-all", key]), result.exitCode == 0 else { return [] }
        return result.stdoutText.components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    public func readIdentity() async -> GitIdentity {
        let entries = await allConfig()
        func source(_ scope: String) -> String {
            switch scope {
            case "local": return "local"
            case "global": return "global"
            default: return "unknown"
            }
        }
        let name = entries.last { $0.key == "user.name" }
        let email = entries.last { $0.key == "user.email" }
        return GitIdentity(
            name: name?.value,
            email: email?.value,
            nameSource: name.map { source($0.scope) } ?? "unknown",
            emailSource: email.map { source($0.scope) } ?? "unknown"
        )
    }

    public struct ConfigValue: Sendable {
        public var key: String
        public var value: String
        public var scope: String
    }

    public func allConfig() async -> [ConfigValue] {
        guard let result = try? await run(["config", "--list", "--show-scope", "--show-origin", "-z"]) else { return [] }
        return GitParser.parseConfig(result.stdout).map { ConfigValue(key: $0.key, value: $0.value, scope: $0.scope) }
    }

    public func config() async -> RepoConfig {
        let entries = await allConfig()
        let local = entries.filter { $0.scope == "local" }.map { ConfigEntry(key: $0.key, value: $0.value, scope: $0.scope) }
        let global = entries.filter { $0.scope == "global" }.map { ConfigEntry(key: $0.key, value: $0.value, scope: $0.scope) }
        let user = await readIdentity()
        let rebase = entries.last { $0.key == "pull.rebase" }?.value
        let ff = entries.last { $0.key == "pull.ff" }?.value
        var pullStrategy: PullStrategy? = nil
        if rebase == "true" || rebase == "merges" || rebase == "interactive" {
            pullStrategy = .rebase
        } else if ff == "only" {
            pullStrategy = .ffOnly
        } else if rebase == "false" {
            pullStrategy = .merge
        }
        var template: String? = nil
        if let templateValue = entries.last(where: { $0.key == "commit.template" })?.value {
            var path = templateValue
            if path.hasPrefix("~/") {
                path = NSHomeDirectory() + String(path.dropFirst(1))
            } else if !path.hasPrefix("/") {
                path = worktree + "/" + path
            }
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)) {
                template = String(decoding: data, as: UTF8.self)
            }
        }
        return RepoConfig(
            local: local,
            global: global,
            path: RepoConfigPaths(
                commonDir: commonDir,
                configPath: URL(fileURLWithPath: commonDir).appendingPathComponent("config").path,
                globalPath: NSHomeDirectory() + "/.gitconfig"
            ),
            user: user,
            pullStrategy: pullStrategy,
            commitTemplate: template
        )
    }

    public func getConfigValue(_ key: String) async -> String? {
        guard let result = try? await run(["config", "--get", key]), result.exitCode == 0 else { return nil }
        return Self.trimNewline(result.stdoutText)
    }

    // MARK: - Status

    public func status() async throws -> RepoStatus {
        let statusResult = try await run(["status", "--porcelain=v2", "-z", "--branch", "--untracked-files=all"])
        let parsed = GitParser.parseStatus(statusResult.stdout)

        let cachedResult = try? await run(["diff", "--cached", "--numstat", "-z", "-M"])
        let cachedStats = cachedResult.map { GitParser.parseNumstat($0.stdout) } ?? [:]
        let worktreeResult = try? await run(["diff", "--numstat", "-z", "-M"])
        let worktreeStats = worktreeResult.map { GitParser.parseNumstat($0.stdout) } ?? [:]
        let conflictResult = try? await run(["diff", "--name-only", "--diff-filter=U", "-z"])
        let conflictPaths = Set(String(decoding: conflictResult?.stdout ?? Data(), as: UTF8.self).components(separatedBy: "\u{0}").filter { !$0.isEmpty })

        var files = parsed.files
        for index in files.indices {
            let path = files[index].path
            let old = files[index].origPath ?? path
            if let stat = cachedStats[path] ?? cachedStats[old] {
                files[index].additions = stat.additions
                files[index].deletions = stat.deletions
                files[index].binary = stat.binary
            } else if let stat = worktreeStats[path] ?? worktreeStats[old] {
                files[index].additions = stat.additions
                files[index].deletions = stat.deletions
                files[index].binary = stat.binary
            }
            if conflictPaths.contains(path) {
                files[index].conflicted = true
            }
        }

        let conflicts = files.filter { $0.conflicted }.count
        let operation = await detectOperation(conflicts: conflicts)
        let stashCount = await readStashCount()

        return RepoStatus(
            worktree: worktree,
            branch: parsed.branch,
            detached: parsed.detached,
            headOid: parsed.headOid,
            unborn: parsed.unborn,
            upstream: parsed.upstream,
            ahead: parsed.ahead,
            behind: parsed.behind,
            files: files,
            operation: operation,
            mergeMessage: operation?.type == .merge ? readGitFile("MERGE_MSG") : nil,
            rebaseStep: operation?.type == .rebase ? readRebaseStep() : nil,
            stashCount: stashCount
        )
    }

    private func readGitFile(_ name: String) -> String? {
        try? String(contentsOfFile: URL(fileURLWithPath: gitDir).appendingPathComponent(name).path, encoding: .utf8)
    }

    private func readRebaseStep() -> String? {
        let base = URL(fileURLWithPath: gitDir)
        if let number = try? String(contentsOf: base.appendingPathComponent("rebase-merge/msgnum"), encoding: .utf8),
           let end = try? String(contentsOf: base.appendingPathComponent("rebase-merge/end"), encoding: .utf8) {
            return "\(number.trimmingCharacters(in: .whitespacesAndNewlines))/\(end.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
        if let applying = try? String(contentsOf: base.appendingPathComponent("rebase-apply/applying"), encoding: .utf8),
           let next = try? String(contentsOf: base.appendingPathComponent("rebase-apply/next"), encoding: .utf8),
           let last = try? String(contentsOf: base.appendingPathComponent("rebase-apply/last"), encoding: .utf8) {
            return "\(applying.trimmingCharacters(in: .whitespacesAndNewlines)) \(next.trimmingCharacters(in: .whitespacesAndNewlines))/\(last.trimmingCharacters(in: .whitespacesAndNewlines))"
        }
        return nil
    }

    private func fileExists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: URL(fileURLWithPath: gitDir).appendingPathComponent(name).path)
    }

    private func detectOperation(conflicts: Int) async -> RepoOperation? {
        if fileExists("MERGE_HEAD") {
            return RepoOperation(type: .merge, detail: readGitFile("MERGE_MSG")?.components(separatedBy: "\n").first, canContinue: conflicts == 0, canAbort: true, canSkip: false, conflicts: conflicts)
        }
        if fileExists("rebase-merge") || fileExists("rebase-apply") {
            return RepoOperation(type: .rebase, detail: readRebaseStep(), canContinue: conflicts == 0, canAbort: true, canSkip: true, conflicts: conflicts)
        }
        if fileExists("CHERRY_PICK_HEAD") {
            return RepoOperation(type: .cherryPick, canContinue: conflicts == 0, canAbort: true, canSkip: true, conflicts: conflicts)
        }
        if fileExists("REVERT_HEAD") {
            return RepoOperation(type: .revert, canContinue: conflicts == 0, canAbort: true, canSkip: true, conflicts: conflicts)
        }
        if fileExists("BISECT_LOG") {
            return RepoOperation(type: .bisect, canContinue: false, canAbort: true, canSkip: false, conflicts: conflicts)
        }
        return nil
    }

    public func readStashCount() async -> Int {
        guard let result = try? await run(["stash", "list", "--format=%gd"]), result.exitCode == 0 else { return 0 }
        return result.stdoutText.components(separatedBy: "\n").filter { !$0.isEmpty }.count
    }

    // MARK: - Log

    public static let logFormat = [
        "%H", "%P", "%an", "%ae", "%at", "%cn", "%ce", "%ct", "%D", "%s", "%G?", "%GS"
    ].joined(separator: "%x1f")

    public static let commitFormat = [
        "%H", "%P", "%an", "%ae", "%at", "%cn", "%ce", "%ct", "%D", "%s", "%G?", "%GS", "%b"
    ].joined(separator: "%x00")

    public func log(_ query: LogQuery) async throws -> LogPage {
        let limit = max(1, min(query.limit, 2000))
        var args = ["log", "-z", "--format=\(Self.logFormat)", "--date-order", "--max-count=\(limit + 1)"]
        if query.skip > 0 { args.append("--skip=\(query.skip)") }
        if let search = query.search?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
            if search.count >= 4 && search.allSatisfy({ $0.isHexDigit }) {
                if let resolved = try? await run(["rev-parse", "--verify", "\(search)^{commit}"]), resolved.exitCode == 0 {
                    let hash = Self.trimNewline(resolved.stdoutText)
                    let result = try await run(["log", "-z", "-n", "1", "--format=\(Self.logFormat)", hash])
                    return LogPage(commits: GitParser.parseLog(result.stdout, remoteNames: []), hasMore: false)
                }
            }
            args.append("--grep=\(search)")
            args.append("--regexp-ignore-case")
        }
        if let author = query.author?.trimmingCharacters(in: .whitespacesAndNewlines), !author.isEmpty {
            args.append("--author=\(author)")
        }
        if let since = query.since {
            args.append("--since=\(ISO8601DateFormatter().string(from: since))")
        }
        if let until = query.until {
            args.append("--until=\(ISO8601DateFormatter().string(from: until))")
        }
        if query.scope == "all" {
            // Do not use --all: it would include refs/stash and private
            // refs/gittree/shelves commits in the history graph.
            args.append("--branches")
            args.append("--remotes")
            args.append("--tags")
            args.append("HEAD")
        } else {
            args.append("HEAD")
        }
        if let path = query.path?.trimmingCharacters(in: .whitespacesAndNewlines), !path.isEmpty {
            args.append("--follow")
            args.append("--")
            args.append(path)
        }
        let result = try await run(args)
        if result.exitCode != 0 {
            let message = GitError.clean(result.stderr)
            if message.range(of: "does not have any commits yet", options: .caseInsensitive) != nil ||
                message.range(of: "unknown revision", options: .caseInsensitive) != nil ||
                message.range(of: "bad revision", options: .caseInsensitive) != nil {
                return LogPage(commits: [], hasMore: false)
            }
            throw GitError.commandFailed(command: "git log", code: result.exitCode, stderr: result.stderr)
        }
        let commits = GitParser.parseLog(result.stdout, remoteNames: [])
        return LogPage(commits: Array(commits.prefix(limit)), hasMore: commits.count > limit)
    }

    public func commitDetail(hash: String) async throws -> CommitDetail {
        let result = try await run(["show", "-s", "-z", "--format=\(Self.commitFormat)", hash])
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git show", code: result.exitCode, stderr: result.stderr)
        }
        let fields = String(decoding: result.stdout, as: UTF8.self).components(separatedBy: "\u{0}")
        guard fields.count >= 12 else { throw GitError.invalidOutput("commit fields") }
        let parents = fields[1].split(separator: " ").map(String.init)
        let author = Person(name: fields[2], email: fields[3], date: Int(fields[4]) ?? 0)
        let committer = Person(name: fields[5], email: fields[6], date: Int(fields[7]) ?? 0)
        let body = fields[12...].joined(separator: "\u{0}").trimmingCharacters(in: .newlines)
        let files = try await commitFiles(hash: hash, parents: parents)
        return CommitDetail(
            hash: fields[0],
            parents: parents,
            subject: fields[9],
            body: body,
            author: author,
            committer: committer,
            refs: GitParser.parseRefDecorations(fields[8], remoteNames: []),
            files: files,
            totalAdditions: files.reduce(0) { $0 + $1.additions },
            totalDeletions: files.reduce(0) { $0 + $1.deletions },
            signatureStatus: fields[10] == "N" || fields[10].isEmpty ? nil : fields[10],
            signatureSigner: fields[11].isEmpty ? nil : fields[11]
        )
    }

    public func commitFiles(hash: String, parents: [String]) async throws -> [ChangedFile] {
        var statusArgs: [String]
        var numstatArgs: [String]
        if parents.count > 1, let first = parents.first {
            statusArgs = ["diff", "--name-status", "-z", "-M", first, hash]
            numstatArgs = ["diff", "--numstat", "-z", "-M", first, hash]
        } else {
            statusArgs = ["diff-tree", "--no-commit-id", "--name-status", "-r", "-z", "-M", hash]
            numstatArgs = ["diff-tree", "--no-commit-id", "--numstat", "-r", "-z", "-M", hash]
            if parents.isEmpty {
                statusArgs.insert("--root", at: 1)
                numstatArgs.insert("--root", at: 1)
            }
        }
        guard let statusResult = try? await run(statusArgs), statusResult.exitCode == 0 else { return [] }
        let files = GitParser.parseNameStatus(statusResult.stdout)
        guard let numstatResult = try? await run(numstatArgs), numstatResult.exitCode == 0 else { return files }
        return GitParser.mergeStats(files: files, stats: GitParser.parseNumstat(numstatResult.stdout))
    }

    // MARK: - Branches, tags, stashes

    public func branches() async throws -> [BranchInfo] {
        let format = ["%(refname)", "%(refname:short)", "%(objectname)", "%(HEAD)", "%(upstream:short)", "%(upstream:track,nobracket)", "%(committerdate:unix)", "%(authorname)", "%(subject)"].joined(separator: "%00")
        let result = try await run(["for-each-ref", "--format=\(format)", "refs/heads", "refs/remotes"])
        var branches = GitParser.parseBranches(result.stdoutText)
        if let worktrees = try? await listWorktrees() {
            for index in branches.indices where !branches[index].isRemote {
                if let worktree = worktrees.first(where: { $0.branch == branches[index].name }) {
                    branches[index].worktreePath = worktree.path
                }
            }
        }
        return branches
    }

    public func tags() async throws -> [TagInfo] {
        let format = ["%(refname)", "%(objectname)", "%(objecttype)", "%(*objectname)", "%(taggername)", "%(creatordate:unix)", "%(contents:subject)", "%(subject)"].joined(separator: "%00")
        let result = try await run(["for-each-ref", "--format=\(format)", "refs/tags"])
        return GitParser.parseTags(result.stdoutText)
    }

    public func stashes() async throws -> [StashEntry] {
        let result = try await run(["stash", "list", "-z", "--format=%gd%x1f%H%x1f%ct%x1f%gs"])
        return GitParser.parseStashes(result.stdout)
    }

    public func submodules() async -> [SubmoduleInfo] {
        guard let result = try? await run(["submodule", "status", "--recursive"]), result.exitCode == 0 else { return [] }
        let statuses = GitParser.parseSubmoduleStatus(result.stdoutText)
        let config = await allConfig()
        return statuses.map { status in
            let key = "submodule.\(status.path).url"
            let url = config.last(where: { $0.key == key })?.value ?? ""
            return SubmoduleInfo(path: status.path, url: url, head: status.head, status: status.status)
        }
    }

    // MARK: - Working file helpers

    public func isInsideWorktree(_ relativePath: String) -> Bool {
        let root = worktree.hasSuffix("/") ? worktree : worktree + "/"
        let resolved = URL(fileURLWithPath: relativePath, relativeTo: URL(fileURLWithPath: worktree)).standardized.path
        return resolved == worktree || resolved.hasPrefix(root)
    }

    public func readWorkingFile(_ relativePath: String, maxBytes: Int = 8 * 1024 * 1024) -> (data: Data, truncated: Bool, size: Int)? {
        guard isInsideWorktree(relativePath) else { return nil }
        let url = URL(fileURLWithPath: worktree).appendingPathComponent(relativePath)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue else { return nil }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        let data = handle.readData(ofLength: maxBytes + 1)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? data.count
        let truncated = data.count > maxBytes
        return (truncated ? Data(data.prefix(maxBytes)) : data, truncated, size)
    }
}