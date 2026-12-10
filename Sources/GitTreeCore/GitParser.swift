import Foundation

public enum GitParser {

    // MARK: - Helpers

    private static func decode(_ data: Data) -> String {
        String(decoding: data, as: UTF8.self)
    }

    private static func nulTokens(_ data: Data) -> [String] {
        decode(data).components(separatedBy: "\u{0}")
    }

    private static func trimNewline(_ value: String) -> String {
        value.hasSuffix("\n") ? String(value.dropLast()) : value
    }

    private static func firstNumber(after marker: String, in text: String) -> Int? {
        guard let range = text.range(of: marker) else { return nil }
        let rest = text[range.upperBound...]
        let digits = rest.prefix { $0.isNumber }
        return Int(digits)
    }

    // MARK: - Status

    public struct ParsedStatus: Sendable {
        public var branch: String?
        public var detached = false
        public var headOid: String?
        public var unborn = false
        public var upstream: String?
        public var ahead = 0
        public var behind = 0
        public var files: [StatusFile] = []
    }

    public static func parseStatus(_ data: Data) -> ParsedStatus {
        var result = ParsedStatus()
        let tokens = nulTokens(data)
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            index += 1
            if token.isEmpty { continue }
            if token.hasPrefix("# branch.oid ") {
                let value = String(token.dropFirst("# branch.oid ".count)).trimmingCharacters(in: .whitespaces)
                if value == "(initial)" {
                    result.unborn = true
                    result.headOid = nil
                } else {
                    result.headOid = value.isEmpty ? nil : value
                }
                continue
            }
            if token.hasPrefix("# branch.head ") {
                let value = String(token.dropFirst("# branch.head ".count)).trimmingCharacters(in: .whitespaces)
                if value == "(detached)" { result.detached = true } else { result.branch = value }
                continue
            }
            if token.hasPrefix("# branch.upstream ") {
                result.upstream = String(token.dropFirst("# branch.upstream ".count)).trimmingCharacters(in: .whitespaces)
                continue
            }
            if token.hasPrefix("# branch.ab ") {
                let rest = String(token.dropFirst("# branch.ab ".count))
                result.ahead = firstNumber(after: "+", in: rest) ?? 0
                result.behind = firstNumber(after: "-", in: rest) ?? 0
                continue
            }
            if token.hasPrefix("1 ") {
                let parts = token.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 9 else { continue }
                let xy = parts[1]
                let path = parts[8]
                guard !path.isEmpty else { continue }
                result.files.append(makeFile(path: path, xy: xy, kind: .ordinary, submodule: parts[2].hasPrefix("S")))
                continue
            }
            if token.hasPrefix("2 ") {
                let parts = token.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 10 else { continue }
                let xy = parts[1]
                let path = parts[9]
                var origPath: String?
                if index < tokens.count {
                    origPath = tokens[index]
                    index += 1
                }
                guard !path.isEmpty else { continue }
                result.files.append(makeFile(path: path, xy: xy, kind: .renamed, origPath: origPath, submodule: parts[2].hasPrefix("S")))
                continue
            }
            if token.hasPrefix("u ") {
                let parts = token.split(separator: " ", maxSplits: 10, omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 11 else { continue }
                let xy = parts[1]
                let path = parts[10]
                guard !path.isEmpty else { continue }
                result.files.append(makeFile(path: path, xy: xy, kind: .unmerged))
                continue
            }
            if token.hasPrefix("? ") {
                let path = String(token.dropFirst(2))
                guard !path.isEmpty else { continue }
                result.files.append(StatusFile(path: path, kind: .untracked, index: ".", worktree: "?", unstaged: true, untracked: true))
                continue
            }
            if token.hasPrefix("! ") {
                let path = String(token.dropFirst(2))
                guard !path.isEmpty else { continue }
                result.files.append(StatusFile(path: path, kind: .ignored, index: ".", worktree: "!", staged: false, unstaged: false))
            }
        }
        return result
    }

    private static func validCode(_ value: Character) -> String {
        let allowed: Set<Character> = ["M", "A", "D", "R", "C", "T", "U", "?"]
        return allowed.contains(value) ? String(value) : "M"
    }

    private static func makeFile(path: String, xy: String, kind: FileStatusKind, origPath: String? = nil, submodule: Bool = false) -> StatusFile {
        let chars = Array(xy)
        let indexCode = chars.indices.contains(0) ? String(chars[0]) : "."
        let worktreeCode = chars.indices.contains(1) ? String(chars[1]) : "."
        let conflicted = kind == .unmerged
        let staged = !conflicted && indexCode != "." && indexCode != " "
        let unstaged = !conflicted && worktreeCode != "." && worktreeCode != " "
        return StatusFile(
            path: path,
            origPath: origPath,
            kind: kind,
            index: staged ? validCode(Character(indexCode)) : ".",
            worktree: unstaged ? validCode(Character(worktreeCode)) : ".",
            staged: staged,
            unstaged: unstaged,
            conflicted: conflicted,
            submodule: submodule
        )
    }

    // MARK: - Numstat / name-status

    public struct NumstatEntry: Sendable {
        public var path: String
        public var oldPath: String?
        public var additions: Int
        public var deletions: Int
        public var binary: Bool
    }

    public static func parseNumstat(_ data: Data) -> [String: NumstatEntry] {
        var result: [String: NumstatEntry] = [:]
        let tokens = nulTokens(data)
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            index += 1
            if token.isEmpty { continue }
            let parts = token.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 3 else { continue }
            var path = parts[2]
            var oldPath: String?
            if path.isEmpty {
                if index + 1 < tokens.count {
                    oldPath = tokens[index]
                    path = tokens[index + 1]
                    index += 2
                } else {
                    continue
                }
            }
            let binary = parts[0] == "-" || parts[1] == "-"
            result[path] = NumstatEntry(
                path: path,
                oldPath: oldPath,
                additions: binary ? 0 : (Int(parts[0]) ?? 0),
                deletions: binary ? 0 : (Int(parts[1]) ?? 0),
                binary: binary
            )
        }
        return result
    }

    public static func parseNameStatus(_ data: Data) -> [ChangedFile] {
        var files: [ChangedFile] = []
        let tokens = nulTokens(data)
        var index = 0
        while index < tokens.count {
            let token = tokens[index]
            index += 1
            if token.isEmpty { continue }
            let status = String(token.prefix(1))
            if status == "R" || status == "C" {
                guard index + 1 < tokens.count else { break }
                let orig = tokens[index]
                let path = tokens[index + 1]
                index += 2
                files.append(ChangedFile(path: path, origPath: orig, status: status))
            } else {
                guard index < tokens.count else { break }
                let path = tokens[index]
                index += 1
                files.append(ChangedFile(path: path, status: status))
            }
        }
        return files
    }

    public static func mergeStats(files: [ChangedFile], stats: [String: NumstatEntry]) -> [ChangedFile] {
        files.map { file in
            var copy = file
            if let stat = stats[file.path] ?? stats[file.origPath ?? ""] {
                copy.additions = stat.additions
                copy.deletions = stat.deletions
                copy.binary = stat.binary
            }
            return copy
        }
    }

    // MARK: - Refs

    public static func parseRefDecorations(_ value: String, remoteNames: [String]) -> [RefLabel] {
        guard !value.isEmpty else { return [] }
        var labels: [RefLabel] = []
        var seen = Set<String>()
        let parts = value.components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for part in parts {
            var kind: RefKind = .branch
            var name = part
            var current = false
            if part.hasPrefix("HEAD -> ") {
                name = String(part.dropFirst("HEAD -> ".count))
                kind = .branch
                current = true
            } else if part == "HEAD" {
                kind = .head
                name = "HEAD"
            } else if part.hasPrefix("tag: ") {
                kind = .tag
                name = String(part.dropFirst("tag: ".count))
            } else if part.hasPrefix("refs/remotes/") {
                kind = .remote
                name = String(part.dropFirst("refs/remotes/".count))
            } else if part.hasPrefix("refs/heads/") {
                kind = .branch
                name = String(part.dropFirst("refs/heads/".count))
            } else if part.hasPrefix("refs/tags/") {
                kind = .tag
                name = String(part.dropFirst("refs/tags/".count))
            } else if part == "refs/stash" || part == "stash" {
                kind = .stash
                name = "stash"
            } else if remoteNames.contains(where: { part.hasPrefix($0 + "/") }) {
                kind = .remote
            }
            let key = "\(kind.rawValue):\(name)"
            if seen.contains(key) { continue }
            seen.insert(key)
            labels.append(RefLabel(kind: kind, name: name, isCurrent: current))
        }
        return labels
    }

    // MARK: - Log

    public static func parseLog(_ data: Data, remoteNames: [String]) -> [CommitSummary] {
        var commits: [CommitSummary] = []
        for token in nulTokens(data) {
            if token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let fields = token.components(separatedBy: "\u{1f}")
            guard fields.count >= 12 else { continue }
            let hash = fields[0]
            guard hash.count >= 7, hash.allSatisfy({ $0.isHexDigit }) else { continue }
            let parents = fields[1].split(separator: " ").map(String.init)
            let author = Person(name: fields[2], email: fields[3], date: Int(fields[4]) ?? 0)
            let committer = Person(name: fields[5], email: fields[6], date: Int(fields[7]) ?? 0)
            let refs = parseRefDecorations(fields[8], remoteNames: remoteNames)
            let signature = fields[10].isEmpty || fields[10] == "N" ? nil : fields[10]
            let signer = fields[11].isEmpty ? nil : fields[11]
            commits.append(CommitSummary(hash: hash, parents: parents, subject: fields[9], author: author, committer: committer, refs: refs, signatureStatus: signature, signatureSigner: signer))
        }
        return commits
    }

    // MARK: - Branches

    public static func parseBranches(_ raw: String) -> [BranchInfo] {
        var branches: [BranchInfo] = []
        for line in raw.components(separatedBy: "\n") where !line.isEmpty {
            let fields = line.components(separatedBy: "\u{0}")
            guard fields.count >= 9 else { continue }
            let refname = fields[0]
            guard !refname.isEmpty else { continue }
            let isRemote = refname.hasPrefix("refs/remotes/")
            let name = fields[1].isEmpty ? refname.replacingOccurrences(of: "refs/heads/", with: "").replacingOccurrences(of: "refs/remotes/", with: "") : fields[1]
            let track = fields[5]
            let ahead = firstNumber(after: "ahead ", in: track) ?? 0
            let behind = firstNumber(after: "behind ", in: track) ?? 0
            let gone = track.contains("gone")
            let remoteName: String? = isRemote ? name.components(separatedBy: "/").first : nil
            branches.append(BranchInfo(
                name: name,
                fullName: refname,
                isRemote: isRemote,
                oid: fields[2],
                isCurrent: fields[3] == "*",
                upstream: fields[4].isEmpty ? nil : fields[4],
                ahead: ahead,
                behind: behind,
                subject: fields[8],
                authorName: fields[7],
                date: Int(fields[6]) ?? 0,
                remoteName: remoteName,
                gone: gone
            ))
        }
        branches.sort { lhs, rhs in
            if lhs.isRemote != rhs.isRemote { return !lhs.isRemote }
            if lhs.isCurrent != rhs.isCurrent { return lhs.isCurrent }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return branches
    }

    // MARK: - Tags

    public static func parseTags(_ raw: String) -> [TagInfo] {
        var tags: [TagInfo] = []
        for line in raw.components(separatedBy: "\n") where !line.isEmpty {
            let fields = line.components(separatedBy: "\u{0}")
            guard fields.count >= 8 else { continue }
            let refname = fields[0]
            guard refname.hasPrefix("refs/tags/") else { continue }
            let name = String(refname.dropFirst("refs/tags/".count))
            let annotated = fields[2] == "tag"
            let subject = fields[6].isEmpty ? fields[7] : fields[6]
            tags.append(TagInfo(
                name: name,
                oid: fields[1],
                targetOid: annotated ? fields[3] : fields[1],
                annotated: annotated,
                subject: subject,
                tagger: fields[4].isEmpty ? nil : fields[4],
                date: Int(fields[5])
            ))
        }
        tags.sort { ($0.date ?? 0) > ($1.date ?? 0) }
        return tags
    }

    // MARK: - Stashes

    public static func parseStashes(_ data: Data) -> [StashEntry] {
        var entries: [StashEntry] = []
        for token in nulTokens(data) {
            if token.isEmpty { continue }
            let fields = token.components(separatedBy: "\u{1f}")
            guard fields.count >= 4 else { continue }
            let selector = fields[0]
            let message = fields[3]
            var branch: String?
            for prefix in ["WIP on ", "On "] {
                if message.hasPrefix(prefix) {
                    let rest = message.dropFirst(prefix.count)
                    if let colon = rest.firstIndex(of: ":") {
                        branch = String(rest[..<colon])
                    }
                    break
                }
            }
            entries.append(StashEntry(selector: selector, oid: fields[1], message: message, date: Int(fields[2]) ?? 0, branch: branch))
        }
        return entries
    }

    // MARK: - Worktrees

    public static func parseWorktrees(_ data: Data) -> [WorktreeInfo] {
        var worktrees: [WorktreeInfo] = []
        var current: [String: String] = [:]
        var flags = Set<String>()
        var currentPath: String?

        func flush() {
            guard let path = currentPath else {
                current.removeAll()
                flags.removeAll()
                return
            }
            let branchRef = current["branch"] ?? ""
            let branch = branchRef.hasPrefix("refs/heads/") ? String(branchRef.dropFirst("refs/heads/".count)) : nil
            let url = URL(fileURLWithPath: path)
            let isFirst = worktrees.isEmpty
            let display = branch ?? url.lastPathComponent
            worktrees.append(WorktreeInfo(
                path: path,
                gitDir: "",
                head: current["HEAD"],
                branch: branch,
                bare: flags.contains("bare"),
                detached: flags.contains("detached"),
                locked: flags.contains("locked"),
                lockReason: current["lockedReason"],
                prunable: flags.contains("prunable"),
                prunableReason: current["prunableReason"],
                isMain: isFirst,
                displayName: display
            ))
            current.removeAll()
            flags.removeAll()
            currentPath = nil
        }

        for token in nulTokens(data) {
            if token.isEmpty {
                flush()
                continue
            }
            if token.hasPrefix("worktree ") {
                flush()
                currentPath = String(token.dropFirst("worktree ".count))
                continue
            }
            if let path = currentPath, path.isEmpty { continue }
            if token.hasPrefix("HEAD ") {
                current["HEAD"] = String(token.dropFirst(5))
            } else if token.hasPrefix("branch ") {
                current["branch"] = String(token.dropFirst(7))
            } else if token == "bare" {
                flags.insert("bare")
            } else if token == "detached" {
                flags.insert("detached")
            } else if token == "locked" || token.hasPrefix("locked ") {
                flags.insert("locked")
                current["lockedReason"] = String(token.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            } else if token == "prunable" || token.hasPrefix("prunable ") {
                flags.insert("prunable")
                current["prunableReason"] = String(token.dropFirst(8)).trimmingCharacters(in: .whitespaces)
            }
        }
        flush()
        return worktrees
    }

    // MARK: - Config

    public struct RawConfigEntry: Sendable {
        public var key: String
        public var value: String
        public var scope: String
    }

    public static func parseConfig(_ data: Data) -> [RawConfigEntry] {
        let tokens = nulTokens(data)
        var entries: [RawConfigEntry] = []
        var index = 0
        while index + 2 < tokens.count {
            let scopeRaw = tokens[index]
            let keyValue = tokens[index + 2]
            index += 3
            if scopeRaw.isEmpty || keyValue.isEmpty { continue }
            let scope: String
            switch scopeRaw {
            case "local", "worktree": scope = "local"
            case "global": scope = "global"
            default: scope = "system"
            }
            if let newline = keyValue.firstIndex(of: "\n") {
                let key = String(keyValue[..<newline])
                let value = String(keyValue[keyValue.index(after: newline)...])
                entries.append(RawConfigEntry(key: key, value: value, scope: scope))
            } else {
                entries.append(RawConfigEntry(key: keyValue, value: "", scope: scope))
            }
        }
        return entries
    }

    // MARK: - Patch

    public struct ParsedPatch: Sendable {
        public var oldPath: String?
        public var newPath: String?
        public var status = "M"
        public var binary = false
        public var oldMode: String?
        public var newMode: String?
        public var hunks: [DiffHunk] = []
        public var additions = 0
        public var deletions = 0
    }

    private static func parseRange(_ token: Substring) -> (start: Int, count: Int)? {
        var value = token
        if value.hasPrefix("-") || value.hasPrefix("+") { value = value.dropFirst() }
        let parts = value.split(separator: ",", omittingEmptySubsequences: false)
        guard let start = Int(parts[0]) else { return nil }
        let count = parts.count > 1 ? Int(parts[1]) ?? 1 : 1
        return (start, count)
    }

    public static func parsePatch(_ raw: String) -> ParsedPatch {
        var patch = ParsedPatch()
        var oldLabel: String?
        var newLabel: String?
        var currentHunk: DiffHunk?
        var oldLine = 0
        var newLine = 0
        var hunkIndex = 0
        var lineIndex = 0
        let lines = raw.components(separatedBy: "\n")
        for line in lines {
            if line.hasPrefix("diff --git ") {
                let rest = String(line.dropFirst("diff --git ".count))
                if let separator = rest.range(of: " b/", options: .backwards) {
                    patch.oldPath = String(rest[..<separator.lowerBound]).replacingOccurrences(of: "a/", with: "", options: .anchored)
                    patch.newPath = String(rest[separator.upperBound...])
                }
                continue
            }
            if line.hasPrefix("old mode ") {
                patch.oldMode = String(line.dropFirst("old mode ".count))
                continue
            }
            if line.hasPrefix("new mode ") {
                patch.newMode = String(line.dropFirst("new mode ".count))
                continue
            }
            if line.hasPrefix("rename from ") {
                patch.oldPath = String(line.dropFirst("rename from ".count))
                patch.status = "R"
                continue
            }
            if line.hasPrefix("rename to ") {
                patch.newPath = String(line.dropFirst("rename to ".count))
                patch.status = "R"
                continue
            }
            if line.hasPrefix("new file mode ") {
                patch.status = "A"
                continue
            }
            if line.hasPrefix("deleted file mode ") {
                patch.status = "D"
                continue
            }
            if line.hasPrefix("--- ") {
                oldLabel = String(line.dropFirst(4))
                continue
            }
            if line.hasPrefix("+++ ") {
                newLabel = String(line.dropFirst(4))
                continue
            }
            if line.hasPrefix("@@ ") {
                let header = line
                let withoutPrefix = line.dropFirst(3)
                guard let end = withoutPrefix.range(of: " @@") else { continue }
                let ranges = withoutPrefix[..<end.lowerBound].split(separator: " ")
                guard ranges.count >= 2,
                      let oldRange = parseRange(ranges[0]),
                      let newRange = parseRange(ranges[1]) else { continue }
                let hunk = DiffHunk(
                    id: "h\(hunkIndex)",
                    header: header,
                    oldStart: oldRange.start,
                    oldLines: oldRange.count,
                    newStart: newRange.start,
                    newLines: newRange.count,
                    lines: []
                )
                hunkIndex += 1
                lineIndex = 0
                oldLine = oldRange.start
                newLine = newRange.start
                patch.hunks.append(hunk)
                currentHunk = hunk
                continue
            }
            guard currentHunk != nil else { continue }
            if line.hasPrefix("+") {
                appendLine(&patch.hunks, hunkIndex: hunkIndex, lineIndex: &lineIndex, type: .add, content: String(line.dropFirst()), oldLine: nil, newLine: newLine)
                newLine += 1
                patch.additions += 1
                continue
            }
            if line.hasPrefix("-") {
                appendLine(&patch.hunks, hunkIndex: hunkIndex, lineIndex: &lineIndex, type: .delete, content: String(line.dropFirst()), oldLine: oldLine, newLine: nil)
                oldLine += 1
                patch.deletions += 1
                continue
            }
            if line.hasPrefix(" ") {
                appendLine(&patch.hunks, hunkIndex: hunkIndex, lineIndex: &lineIndex, type: .context, content: String(line.dropFirst()), oldLine: oldLine, newLine: newLine)
                oldLine += 1
                newLine += 1
                continue
            }
            if line.hasPrefix("\\ No newline at end of file") {
                appendLine(&patch.hunks, hunkIndex: hunkIndex, lineIndex: &lineIndex, type: .noNewline, content: "", oldLine: nil, newLine: nil)
                continue
            }
            if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
                patch.binary = true
            }
        }

        if oldLabel == "/dev/null" { patch.status = "A" }
        else if newLabel == "/dev/null" { patch.status = "D" }
        if let oldLabel, oldLabel != "/dev/null" {
            let path = String(oldLabel.dropFirst(2))
            if patch.oldPath == nil { patch.oldPath = path }
        }
        if let newLabel, newLabel != "/dev/null", patch.newPath == nil {
            patch.newPath = String(newLabel.dropFirst(2))
        }
        if patch.oldPath == nil { patch.oldPath = patch.newPath }
        if patch.newPath == nil { patch.newPath = patch.oldPath }
        if let oldPath = patch.oldPath, let newPath = patch.newPath,
           oldPath != newPath, patch.status != "A", patch.status != "D", patch.status != "R" {
            patch.status = "R"
            patch.oldPath = oldPath
            patch.newPath = newPath
        }
        return patch
    }

    private static func appendLine(
        _ hunks: inout [DiffHunk],
        hunkIndex: Int,
        lineIndex: inout Int,
        type: DiffLineType,
        content: String,
        oldLine: Int?,
        newLine: Int?
    ) {
        guard hunks.indices.contains(hunkIndex - 1) else { return }
        let line = DiffLine(id: "h\(hunkIndex - 1)-l\(lineIndex)", type: type, content: content, oldLine: oldLine, newLine: newLine)
        lineIndex += 1
        hunks[hunkIndex - 1].lines.append(line)
    }

    // MARK: - Blame

    public static func parseBlame(_ data: Data) -> [BlameLine] {
        let text = decode(data)
        var result: [BlameLine] = []
        var commit = ""
        var originalLine = 0
        var finalLine = 0
        var author = ""
        var authorEmail = ""
        var authorTime = 0
        var summary = ""
        var filename = ""
        var boundary = false
        var inRecord = false

        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("\t") {
                guard inRecord else { continue }
                result.append(BlameLine(
                    finalLine: finalLine,
                    originalLine: originalLine,
                    commit: commit,
                    author: author,
                    authorEmail: authorEmail,
                    authorTime: authorTime,
                    summary: summary,
                    filename: filename,
                    content: String(line.dropFirst()),
                    isBoundary: boundary
                ))
                inRecord = false
                continue
            }
            let fields = line.split(separator: " ")
            if fields.count >= 3, fields[0].count >= 7, fields[0].allSatisfy({ $0.isHexDigit }),
               let original = Int(fields[1]), let final = Int(fields[2]) {
                commit = String(fields[0])
                originalLine = original
                finalLine = final
                author = ""
                authorEmail = ""
                authorTime = 0
                summary = ""
                filename = ""
                boundary = false
                inRecord = true
                continue
            }
            guard inRecord else { continue }
            if line.hasPrefix("author ") {
                author = String(line.dropFirst("author ".count))
            } else if line.hasPrefix("author-mail ") {
                authorEmail = String(line.dropFirst("author-mail ".count)).trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            } else if line.hasPrefix("author-time ") {
                authorTime = Int(line.dropFirst("author-time ".count)) ?? 0
            } else if line.hasPrefix("summary ") {
                summary = String(line.dropFirst("summary ".count))
            } else if line.hasPrefix("filename ") {
                filename = String(line.dropFirst("filename ".count))
            } else if line == "boundary" {
                boundary = true
            }
        }
        return result
    }

    // MARK: - Submodules

    public struct SubmoduleStatus: Sendable {
        public var path: String
        public var head: String?
        public var status: String
    }

    public static func parseSubmoduleStatus(_ raw: String) -> [SubmoduleStatus] {
        var result: [SubmoduleStatus] = []
        for line in raw.components(separatedBy: "\n") where !line.isEmpty {
            let marker = line.first ?? " "
            let rest = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            let parts = rest.split(separator: " ", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            let status: String
            switch marker {
            case "-": status = "uninitialized"
            case "+": status = "modified"
            case "U": status = "conflict"
            default: status = "up-to-date"
            }
            var path = parts[1]
            if let describeRange = path.range(of: " (", options: .backwards) {
                path = String(path[..<describeRange.lowerBound])
            }
            result.append(SubmoduleStatus(path: path, head: parts[0], status: status))
        }
        return result
    }

    // MARK: - Stash files

    public static func parseStashNameStatus(_ data: Data) -> [ChangedFile] {
        parseNameStatus(data)
    }
}