import Foundation

public struct FileSearchMatch: Identifiable, Hashable, Sendable {
    public var id: String { "\(path)\u{1f}\(line)\u{1f}\(lineText)" }
    public var path: String
    public var line: Int
    public var lineText: String
    public init(path: String, line: Int, lineText: String) {
        self.path = path
        self.line = line
        self.lineText = lineText
    }
}

public extension GitRepository {
    func searchFiles(query: String, caseSensitive: Bool = false, wholeWord: Bool = false) async throws -> [FileSearchMatch] {
        let value = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return [] }
        var args = ["grep", "--no-color", "-n", "-I", "-z", "--full-name", "--fixed-strings", "--max-count=100", "-e", value]
        if !caseSensitive { args.append("-i") }
        if wholeWord { args.append("-w") }
        args.append("--")
        let result = try await run(args, timeout: 120)
        if result.exitCode == 1 { return [] }
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git grep", code: result.exitCode, stderr: result.stderr)
        }
        return Self.parseGrepMatches(result.stdout)
    }

    func workingFileContent(path: String) async throws -> String {
        let url = URL(fileURLWithPath: worktree).appendingPathComponent(path)
        let data = try Data(contentsOf: url)
        guard data.count <= 2_000_000 else {
            throw GitError.message("文件过大（\(data.count) 字节），请在外部编辑器中打开")
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw GitError.message("二进制文件无法在文本查看器中打开")
        }
        return text
    }

    static func parseGrepMatches(_ data: Data) -> [FileSearchMatch] {
        let text = String(decoding: data, as: UTF8.self)
        var rest = text[...]
        var matches: [FileSearchMatch] = []
        while let firstNUL = rest.firstIndex(of: "\0") {
            let path = String(rest[..<firstNUL])
            rest = rest[rest.index(after: firstNUL)...]
            guard let secondNUL = rest.firstIndex(of: "\0") else { break }
            let lineNumber = Int(String(rest[..<secondNUL]).trimmingCharacters(in: .whitespaces)) ?? 0
            rest = rest[rest.index(after: secondNUL)...]
            let lineText: String
            if let newline = rest.firstIndex(of: "\n") {
                lineText = String(rest[..<newline])
                rest = rest[rest.index(after: newline)...]
            } else {
                lineText = String(rest)
                rest = ""
            }
            if !path.isEmpty, lineNumber > 0 {
                matches.append(FileSearchMatch(path: path, line: lineNumber, lineText: lineText))
                if matches.count >= 1000 { break }
            }
            if rest.isEmpty { break }
        }
        return matches
    }
}