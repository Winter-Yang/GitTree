import XCTest
@testable import GitTreeCore

final class FileSearchTests: XCTestCase {
    func testSearchFilesCaseSensitivityAndWholeWord() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeSearch-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Search User"])
        _ = try await repo.run(["config", "user.email", "search@example.com"])
        try "Alpha needle\nsecond Needle line\nneedles in haystack\n".write(to: dir.appendingPathComponent("first.txt"), atomically: true, encoding: .utf8)
        try "nothing here\n".write(to: dir.appendingPathComponent("second.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["first.txt", "second.txt"])
        _ = try await repo.commit(message: "search base")

        let caseSensitive = try await repo.searchFiles(query: "Needle", caseSensitive: true)
        XCTAssertEqual(caseSensitive.count, 1)
        XCTAssertEqual(caseSensitive[0].path, "first.txt")
        XCTAssertEqual(caseSensitive[0].line, 2)

        let insensitive = try await repo.searchFiles(query: "needle", caseSensitive: false)
        XCTAssertEqual(insensitive.count, 3)
        XCTAssertTrue(insensitive.contains { $0.lineText.contains("needles") })

        let wholeWord = try await repo.searchFiles(query: "needle", caseSensitive: false, wholeWord: true)
        XCTAssertEqual(wholeWord.count, 2)
        XCTAssertFalse(wholeWord.contains { $0.lineText.contains("needles") })

        let none = try await repo.searchFiles(query: "zzz-not-found")
        XCTAssertTrue(none.isEmpty)

        let content = try await repo.workingFileContent(path: "first.txt")
        XCTAssertTrue(content.contains("Alpha needle"))
    }
}
