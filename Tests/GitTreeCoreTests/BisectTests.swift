import XCTest
@testable import GitTreeCore

final class BisectTests: XCTestCase {
    func testBisectFindsFirstBadCommit() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeBisect-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Bisect User"])
        _ = try await repo.run(["config", "user.email", "bisect@example.com"])
        var hashes: [String] = []
        for index in 0..<8 {
            try "state=\(index)\n".write(to: dir.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
            try await repo.stage(["state.txt"])
            hashes.append(try await repo.commit(message: "commit \(index)"))
        }
        let firstBad = hashes[4]
        let start = try await repo.bisectStart(bad: hashes[7], good: hashes[0])
        XCTAssertTrue(start.ok, start.message)
        let status = await repo.bisectStatus()
        XCTAssertTrue(status.active)
        XCTAssertNil(status.firstBad)

        var found: String?
        for _ in 0..<6 {
            let head = try await repo.runText(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = try String(contentsOfFile: dir.appendingPathComponent("state.txt").path, encoding: .utf8)
            let index = Int(value.replacingOccurrences(of: "state=", with: "").trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            let mark = try await repo.bisectMark(good: index < 4)
            if let bad = GitRepository.bisectFirstBad(in: mark.output) ?? GitRepository.bisectFirstBad(in: mark.message) {
                found = bad
                break
            }
            if head.isEmpty { break }
        }
        XCTAssertEqual(found, firstBad)
        let completed = await repo.bisectStatus()
        XCTAssertEqual(GitRepository.bisectFirstBad(in: completed.log), firstBad)
        try await repo.bisectReset()
        let reset = await repo.bisectStatus()
        XCTAssertFalse(reset.active)
    }
}