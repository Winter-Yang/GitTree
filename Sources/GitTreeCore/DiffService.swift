import Foundation

private let imageMimes: [String: String] = [
    "png": "image/png",
    "jpg": "image/jpeg",
    "jpeg": "image/jpeg",
    "gif": "image/gif",
    "webp": "image/webp",
    "bmp": "image/bmp",
    "ico": "image/x-icon",
    "svg": "image/svg+xml"
]

private let languageMap: [String: String] = [
    "ts": "typescript", "tsx": "tsx", "js": "javascript", "jsx": "jsx",
    "json": "json", "css": "css", "scss": "scss", "html": "html",
    "md": "markdown", "swift": "swift", "py": "python", "rs": "rust",
    "go": "go", "java": "java", "kt": "kotlin", "rb": "ruby",
    "sh": "bash", "yml": "yaml", "yaml": "yaml", "toml": "toml",
    "xml": "xml", "sql": "sql", "c": "c", "h": "c", "cpp": "cpp",
    "hpp": "cpp", "m": "objectivec", "mm": "objectivec"
]

private func looksBinary(_ data: Data) -> Bool {
    data.prefix(8000).contains(0)
}

private func language(for path: String) -> String? {
    languageMap[URL(fileURLWithPath: path).pathExtension.lowercased()]
}

private func imageMime(for path: String) -> String? {
    imageMimes[URL(fileURLWithPath: path).pathExtension.lowercased()]
}

private func emptyDiff(path: String, status: String, oldLabel: String, newLabel: String) -> FileDiff {
    FileDiff(path: path, status: status, oldLabel: oldLabel, newLabel: newLabel, language: language(for: path))
}

private func syntheticAddDiff(path: String, data: Data) -> FileDiff {
    let text = String(decoding: data, as: UTF8.self)
    var lines = text.components(separatedBy: "\n")
    if lines.last == "" { lines.removeLast() }
    var result = emptyDiff(path: path, status: "A", oldLabel: "/dev/null", newLabel: "b/\(path)")
    let diffLines = lines.enumerated().map { index, line in
        DiffLine(id: "h0-l\(index)", type: .add, content: line, oldLine: nil, newLine: index + 1)
    }
    result.hunks = [DiffHunk(
        id: "h0",
        header: "@@ -0,0 +\(lines.count) \(lines.isEmpty ? 0 : 1) @@",
        oldStart: 0,
        oldLines: 0,
        newStart: 1,
        newLines: lines.count,
        lines: diffLines
    )]
    result.additions = lines.count
    return result
}

private struct RevisionFile {
    var data: Data
    var binary: Bool
    var size: Int
    var truncated: Bool
}

public extension GitRepository {

    func diff(_ options: RepoDiffOptions) async throws -> FileDiff {
        let config = await config()
        let contextLines = max(0, min(options.contextLines, 50))
        let ignoreWhitespace = options.ignoreWhitespace

        if options.untracked {
            guard let file = readWorkingFile(options.path) else {
                return emptyDiff(path: options.path, status: "D", oldLabel: "a/\(options.path)", newLabel: "/dev/null")
            }
            if looksBinary(file.data) || imageMime(for: options.path) != nil {
                var result = emptyDiff(path: options.path, status: "A", oldLabel: "/dev/null", newLabel: "b/\(options.path)")
                result.binary = true
                result.imageMime = imageMime(for: options.path)
                result.newImage = file.data
                return result
            }
            return syntheticAddDiff(path: options.path, data: file.data)
        }

        var args = ["diff", "--no-color", "--no-ext-diff", "-M", "-U\(contextLines)"]
        if ignoreWhitespace { args.append("--ignore-all-space") }
        var oldLabel = "HEAD"
        var newLabel = "工作区"

        if let commit = options.commit {
            var parent = options.parent
            if parent == nil {
                if let result = try? await run(["rev-parse", "--verify", "\(commit)^"]), result.exitCode == 0 {
                    parent = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    parent = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
                }
            }
            args.append(parent ?? "4b825dc642cb6eb9a060e54bf8d69288fbee4904")
            args.append(commit)
            oldLabel = parent == "4b825dc642cb6eb9a060e54bf8d69288fbee4904" ? "空" : String((parent ?? "").prefix(8))
            newLabel = String(commit.prefix(8))
        } else if options.staged {
            args.append("--cached")
            oldLabel = "HEAD"
            newLabel = "暂存区"
        } else {
            oldLabel = "暂存区"
            newLabel = "工作区"
        }
        args.append("--")
        args.append(options.path)

        let result: GitResult
        do {
            result = try await run(args)
        } catch {
            var failure = emptyDiff(path: options.path, status: "M", oldLabel: oldLabel, newLabel: newLabel)
            failure.large = true
            failure.tooLarge = true
            failure.message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return failure
        }
        guard result.exitCode == 0 else {
            var failure = emptyDiff(path: options.path, status: "M", oldLabel: oldLabel, newLabel: newLabel)
            failure.message = GitError.clean(result.stderr)
            return failure
        }
        let patchText = result.stdoutText
        if patchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return emptyDiff(path: options.path, status: "M", oldLabel: oldLabel, newLabel: newLabel)
        }
        let patch = GitParser.parsePatch(patchText)
        var fileDiff = FileDiff(
            path: options.path,
            oldPath: patch.oldPath,
            status: patch.status,
            binary: patch.binary,
            large: patchText.count > 1_500_000,
            message: patch.hunks.isEmpty && !patch.binary ? "此文件没有文本变化（仅模式或元数据变化）。" : nil,
            oldLabel: oldLabel,
            newLabel: newLabel,
            hunks: patch.hunks,
            additions: patch.additions,
            deletions: patch.deletions,
            language: language(for: options.path)
        )
        if patch.binary || imageMime(for: options.path) != nil {
            fileDiff.binary = true
            fileDiff.imageMime = imageMime(for: options.path)
            fileDiff.oldImage = await fileVersionData(path: patch.oldPath ?? options.path, side: .old, options: options)
            fileDiff.newImage = await fileVersionData(path: options.path, side: .new, options: options)
            fileDiff.message = "二进制文件"
        }
        _ = config
        return fileDiff
    }

    func fileVersionData(path: String, side: DiffFileSide, options: RepoDiffOptions) async -> Data? {
        if options.untracked {
            return side == .new ? readWorkingFile(path)?.data : nil
        }
        var revision: String?
        var useIndex = false
        var useWorking = false
        if let commit = options.commit {
            if side == .old {
                if let parent = options.parent {
                    revision = parent
                } else if let result = try? await run(["rev-parse", "\(commit)^"]), result.exitCode == 0 {
                    revision = result.stdoutText.trimmingCharacters(in: .whitespacesAndNewlines)
                } else {
                    revision = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"
                }
            } else {
                revision = commit
            }
        } else if options.staged {
            useIndex = side == .new
            revision = side == .old ? "HEAD" : nil
        } else {
            if side == .old {
                useIndex = true
            } else {
                useWorking = true
            }
        }
        var data: Data?
        if useWorking {
            data = readWorkingFile(path)?.data
        } else if useIndex {
            if let result = try? await run(["show", ":\(path)"]), result.exitCode == 0 {
                data = result.stdout
            }
        } else if let revision {
            if let result = try? await run(["show", "\(revision):\(path)"]), result.exitCode == 0 {
                data = result.stdout
            }
        }
        guard let data, data.count <= 12 * 1024 * 1024 else { return nil }
        return data
    }

    // MARK: - Conflict versions

    func conflictVersions(path: String) async -> ConflictVersions {
        func staged(_ stage: Int) async -> Data? {
            guard let result = try? await run(["show", ":\(stage):\(path)"]), result.exitCode == 0 else { return nil }
            return result.stdout
        }
        let base = await staged(1)
        let ours = await staged(2)
        let theirs = await staged(3)
        return ConflictVersions(base: base, ours: ours, theirs: theirs)
    }

    func compareFiles(base: String, target: String) async throws -> [ChangedFile] {
        let names = try await run(["diff", "--name-status", "-z", "-M", base, target])
        guard names.exitCode == 0 else {
            throw GitError.commandFailed(command: "git diff", code: names.exitCode, stderr: names.stderr)
        }
        var files = GitParser.parseNameStatus(names.stdout)
        let stats = try await run(["diff", "--numstat", "-z", "-M", base, target])
        if stats.exitCode == 0 {
            files = GitParser.mergeStats(files: files, stats: GitParser.parseNumstat(stats.stdout))
        }
        return files
    }

    func compareDiff(base: String, target: String, path: String) async throws -> FileDiff {
        let result = try await run(["diff", "--no-color", "--no-ext-diff", "-M", "-U3", base, target, "--", path])
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git diff", code: result.exitCode, stderr: result.stderr)
        }
        let patch = GitParser.parsePatch(result.stdoutText)
        var diff = FileDiff(
            path: path,
            oldPath: patch.oldPath,
            status: patch.status,
            binary: patch.binary,
            message: patch.binary ? "二进制文件" : nil,
            oldLabel: String(base.prefix(8)),
            newLabel: String(target.prefix(8)),
            hunks: patch.hunks,
            additions: patch.additions,
            deletions: patch.deletions,
            language: language(for: path)
        )
        if patch.binary { diff.binary = true }
        return diff
    }

    // MARK: - File versions for the editor

    func workingFile(_ path: String) -> Data? {
        readWorkingFile(path)?.data
    }

    func commitMessageTemplate() async -> String? {
        await config().commitTemplate
    }

    func mergeMessage() -> String? {
        readGitFilePublic("MERGE_MSG")
    }

    func readGitFilePublic(_ name: String) -> String? {
        try? String(contentsOfFile: URL(fileURLWithPath: gitDir).appendingPathComponent(name).path, encoding: .utf8)
    }

    // MARK: - Stash diffs

    func stashFiles(_ selector: String) async throws -> [ChangedFile] {
        let result = try await run(["stash", "show", "--name-status", "-z", "--include-untracked", selector])
        let files = GitParser.parseNameStatus(result.stdout)
        if let numberResult = try? await run(["stash", "show", "--numstat", "-z", "--include-untracked", selector]), numberResult.exitCode == 0 {
            return GitParser.mergeStats(files: files, stats: GitParser.parseNumstat(numberResult.stdout))
        }
        return files
    }

    func stashDiff(_ selector: String, path: String) async throws -> FileDiff {
        let parent = "\(selector)^"
        let result = try await run(["diff", "--no-color", "--no-ext-diff", "-M", "-U3", parent, selector, "--", path])
        let patch = GitParser.parsePatch(result.stdoutText)
        if patch.hunks.isEmpty {
            if let untracked = try? await run(["show", "\(selector)^3:\(path)"]) {
                return syntheticAddDiff(path: path, data: untracked.stdout)
            }
        }
        return FileDiff(
            path: path,
            oldPath: patch.oldPath,
            status: patch.status,
            binary: patch.binary,
            message: patch.binary ? "二进制文件" : nil,
            oldLabel: parent,
            newLabel: selector,
            hunks: patch.hunks,
            additions: patch.additions,
            deletions: patch.deletions,
            language: language(for: path)
        )
    }
}

public enum DiffFileSide: Sendable {
    case old
    case new
}

public enum DiffPatchBuilder {
    public static func hunkPatch(path: String, status: String, oldPath: String?, hunk: DiffHunk) -> String {
        var header: String
        if status == "A" {
            header = "diff --git a/\(path) b/\(path)\nnew file mode 100644\n--- /dev/null\n+++ b/\(path)\n"
        } else if status == "D" {
            header = "diff --git a/\(path) b/\(path)\ndeleted file mode 100644\n--- a/\(path)\n+++ /dev/null\n"
        } else {
            let old = oldPath ?? path
            header = "diff --git a/\(old) b/\(path)\n--- a/\(old)\n+++ b/\(path)\n"
        }
        var body = ""
        for line in hunk.lines {
            switch line.type {
            case .add: body += "+\(line.content)\n"
            case .delete: body += "-\(line.content)\n"
            case .context: body += " \(line.content)\n"
            case .noNewline: body += "\\ No newline at end of file\n"
            }
        }
        return header + hunk.header + "\n" + body
    }

    /// Builds a patch containing only the selected lines. Currently limited to
    /// modified files (M), where line staging has unambiguous old/new sides.
    public static func linesPatch(diff: FileDiff, selected: Set<LineSelection>) -> String? {
        guard diff.status == "M", !diff.binary, !diff.hunks.isEmpty else { return nil }
        guard !selected.isEmpty else { return nil }
        let path = diff.path
        let oldPath = diff.oldPath ?? path
        var pieces: [String] = []
        for (hunkIndex, hunk) in diff.hunks.enumerated() {
            let indexes = selected.filter { $0.hunkIndex == hunkIndex }.map { $0.lineIndex }.sorted()
            guard !indexes.isEmpty else { continue }
            let selectedSet = Set(indexes)
            var groups: [(start: Int, end: Int)] = []
            var currentStart: Int?
            var lastSelected: Int?
            for index in 0..<hunk.lines.count {
                if selectedSet.contains(index) {
                    if currentStart == nil { currentStart = index }
                    lastSelected = index
                } else if currentStart != nil, hunk.lines[index].type != .context {
                    groups.append((currentStart!, lastSelected!))
                    currentStart = nil
                    lastSelected = nil
                }
            }
            if let currentStart, let lastSelected {
                groups.append((currentStart, lastSelected))
            }
            for group in groups {
                var start = group.start
                var contextBefore = 0
                while start > 0 && contextBefore < 3 && hunk.lines[start - 1].type == .context {
                    start -= 1
                    contextBefore += 1
                }
                var end = group.end
                var contextAfter = 0
                while end < hunk.lines.count - 1 && contextAfter < 3 && hunk.lines[end + 1].type == .context {
                    end += 1
                    contextAfter += 1
                }
                var body = ""
                var oldCount = 0
                var newCount = 0
                var firstOld: Int?
                var firstNew: Int?
                var previousOld: Int?
                var previousNew: Int?
                for index in 0..<start {
                    if let value = hunk.lines[index].oldLine { previousOld = value }
                    if let value = hunk.lines[index].newLine { previousNew = value }
                }
                for index in start...end {
                    let line = hunk.lines[index]
                    if let old = line.oldLine { oldCount += 1; if firstOld == nil { firstOld = old } }
                    if let new = line.newLine { newCount += 1; if firstNew == nil { firstNew = new } }
                    switch line.type {
                    case .add: body += "+\(line.content)\n"
                    case .delete: body += "-\(line.content)\n"
                    case .context: body += " \(line.content)\n"
                    case .noNewline: body += "\\ No newline at end of file\n"
                    }
                }
                let oldStart = firstOld ?? previousOld ?? 0
                let newStart = firstNew ?? previousNew ?? 0
                let header = "@@ -\(oldStart),\(oldCount) +\(newStart),\(newCount) @@"
                pieces.append(header + "\n" + body)
            }
        }
        guard !pieces.isEmpty else { return nil }
        let header = "diff --git a/\(oldPath) b/\(path)\n--- a/\(oldPath)\n+++ b/\(path)\n"
        return header + pieces.joined()
    }
}