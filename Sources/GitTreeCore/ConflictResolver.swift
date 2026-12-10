import Foundation

public enum ConflictChoice: String, CaseIterable, Sendable {
    case ours
    case theirs
    case both
    case base
}

public struct ConflictHunk: Identifiable, Sendable {
    public var id: Int
    public var markerLine: Int
    public var ours: [String]
    public var theirs: [String]
    public var base: [String]
    public var hasBase: Bool

    public var oursText: String { ours.joined(separator: "\n") }
    public var theirsText: String { theirs.joined(separator: "\n") }
    public var baseText: String { base.joined(separator: "\n") }
}

public enum ConflictSegment: Sendable {
    case text([String])
    case hunk(Int)
}

public struct ConflictFileDocument: Sendable {
    public var segments: [ConflictSegment]
    public var hunks: [ConflictHunk]
    public init(segments: [ConflictSegment], hunks: [ConflictHunk]) {
        self.segments = segments
        self.hunks = hunks
    }
}

public extension GitRepository {
    func conflictDocument(path: String) async throws -> ConflictFileDocument {
        let data = try Data(contentsOf: URL(fileURLWithPath: worktree).appendingPathComponent(path))
        guard let text = String(data: data, encoding: .utf8) else {
            throw GitError.message("二进制文件无法逐块解决")
        }
        return Self.parseConflictDocument(text)
    }

    func resolveConflictHunks(path: String, choices: [Int: ConflictChoice]) async throws {
        let url = URL(fileURLWithPath: worktree).appendingPathComponent(path)
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw GitError.message("二进制文件无法逐块解决")
        }
        let document = Self.parseConflictDocument(text)
        guard !document.hunks.isEmpty else {
            throw GitError.message("文件中没有可逐块解决的冲突标记")
        }
        var lines: [String] = []
        for segment in document.segments {
            switch segment {
            case .text(let value):
                lines.append(contentsOf: value)
            case .hunk(let id):
                guard let choice = choices[id], let hunk = document.hunks.first(where: { $0.id == id }) else {
                    throw GitError.message("还有未选择的冲突块")
                }
                switch choice {
                case .ours: lines.append(contentsOf: hunk.ours)
                case .theirs: lines.append(contentsOf: hunk.theirs)
                case .both: lines.append(contentsOf: hunk.ours + hunk.theirs)
                case .base:
                    guard hunk.hasBase else { throw GitError.message("该冲突没有 Base 版本") }
                    lines.append(contentsOf: hunk.base)
                }
            }
        }
        let resolved = lines.joined(separator: "\n")
        let permissions = (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue
        try resolved.write(to: url, atomically: true, encoding: .utf8)
        if let permissions {
            try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
        }
        let add = try await run(["add", "--", path], timeout: 60)
        guard add.exitCode == 0 else {
            throw GitError.commandFailed(command: "git add", code: add.exitCode, stderr: add.stderr)
        }
    }

    static func parseConflictDocument(_ text: String) -> ConflictFileDocument {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var segments: [ConflictSegment] = []
        var hunks: [ConflictHunk] = []
        var textBuffer: [String] = []

        func flushText() {
            if !textBuffer.isEmpty {
                segments.append(.text(textBuffer))
                textBuffer = []
            }
        }

        var index = 0
        while index < lines.count {
            let line = lines[index]
            guard line.hasPrefix("<<<<<<<") else {
                textBuffer.append(line)
                index += 1
                continue
            }
            let start = index
            var cursor = index + 1
            var ours: [String] = []
            while cursor < lines.count, !lines[cursor].hasPrefix("|||||||"), !lines[cursor].hasPrefix("=======") {
                ours.append(lines[cursor])
                cursor += 1
            }
            var base: [String] = []
            var hasBase = false
            if cursor < lines.count, lines[cursor].hasPrefix("|||||||") {
                hasBase = true
                cursor += 1
                while cursor < lines.count, !lines[cursor].hasPrefix("=======") {
                    base.append(lines[cursor])
                    cursor += 1
                }
            }
            guard cursor < lines.count, lines[cursor].hasPrefix("=======") else {
                textBuffer.append(contentsOf: lines[start..<min(cursor + 1, lines.count)])
                index = min(cursor + 1, lines.count)
                continue
            }
            cursor += 1
            var theirs: [String] = []
            while cursor < lines.count, !lines[cursor].hasPrefix(">>>>>>>") {
                theirs.append(lines[cursor])
                cursor += 1
            }
            guard cursor < lines.count, lines[cursor].hasPrefix(">>>>>>>") else {
                textBuffer.append(contentsOf: lines[start..<min(cursor + 1, lines.count)])
                index = min(cursor + 1, lines.count)
                continue
            }
            flushText()
            let id = hunks.count
            hunks.append(ConflictHunk(id: id, markerLine: start + 1, ours: ours, theirs: theirs, base: base, hasBase: hasBase))
            segments.append(.hunk(id))
            index = cursor + 1
        }
        flushText()
        return ConflictFileDocument(segments: segments, hunks: hunks)
    }
}
