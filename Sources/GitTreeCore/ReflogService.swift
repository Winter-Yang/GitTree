import Foundation

public extension GitRepository {
    func reflog(limit: Int = 200) async throws -> [ReflogEntry] {
        let safeLimit = max(1, min(limit, 1000))
        let format = "%H%x00%h%x00%gd%x00%gs%x00%gn%x00%ge%x00"
        let result = try await run(["reflog", "show", "HEAD", "-n", "\(safeLimit)", "--date=unix", "--format=\(format)"])
        guard result.exitCode == 0 else {
            if result.stderr.contains("does not have any commits") || result.stderr.contains("unknown revision") {
                return []
            }
            throw GitError.commandFailed(command: "git reflog", code: result.exitCode, stderr: result.stderr)
        }
        var entries: [ReflogEntry] = []
        let records = result.stdoutText.split(separator: "\n", omittingEmptySubsequences: true)
        for (index, record) in records.enumerated() {
            let fields = record.split(separator: "\0", omittingEmptySubsequences: false)
            guard fields.count >= 6 else { continue }
            let hash = String(fields[0])
            let shortHash = String(fields[1])
            let selector = String(fields[2])
            let action = fields[3].isEmpty ? "(无说明)" : String(fields[3])
            let author = fields[4].isEmpty ? "未知" : String(fields[4])
            let email = String(fields[5])
            var date = 0
            if let open = selector.range(of: "@{"), let close = selector.range(of: "}", options: .backwards) {
                date = Int(selector[open.upperBound..<close.lowerBound]) ?? 0
            }
            entries.append(ReflogEntry(index: index, selector: selector, hash: hash, shortHash: shortHash, action: action, author: author, email: email, date: date))
        }
        return entries
    }
}
