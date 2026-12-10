import XCTest
@testable import GitTreeCore

final class CommitSignatureTests: XCTestCase {
    func testSSHSignedCommitShowsSignatureStatus() async throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/ssh-keygen") else {
            throw XCTSkip("ssh-keygen is not available")
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeSig-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        _ = try await repo.run(["config", "user.name", "Signature Tester"])
        _ = try await repo.run(["config", "user.email", "signature@example.com"])

        let keyURL = dir.appendingPathComponent("signing-key")
        let keygen = Process()
        keygen.executableURL = URL(fileURLWithPath: "/usr/bin/ssh-keygen")
        keygen.arguments = ["-q", "-t", "ed25519", "-N", "", "-f", keyURL.path]
        keygen.standardOutput = FileHandle.nullDevice
        keygen.standardError = FileHandle.nullDevice
        do { try keygen.run() } catch { throw XCTSkip("could not start ssh-keygen: \(error)") }
        keygen.waitUntilExit()
        guard keygen.terminationStatus == 0 else { throw XCTSkip("ssh-keygen failed") }
        let publicKey = try String(contentsOfFile: keyURL.path + ".pub", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let allowedURL = dir.appendingPathComponent("allowed-signers")
        try "signature@example.com \(publicKey)\n".write(to: allowedURL, atomically: true, encoding: .utf8)

        _ = try await repo.run(["config", "gpg.format", "ssh"])
        _ = try await repo.run(["config", "user.signingkey", keyURL.path])
        _ = try await repo.run(["config", "commit.gpgsign", "true"])
        _ = try await repo.run(["config", "gpg.ssh.allowedSignersFile", allowedURL.path])
        try "signed content\n".write(to: dir.appendingPathComponent("signed.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["signed.txt"])
        let hash = try await repo.commit(message: "signed commit")

        let page = try await repo.log(LogQuery(worktree: dir.path, scope: "head", limit: 5))
        let summary = try XCTUnwrap(page.commits.first)
        XCTAssertEqual(summary.hash, hash)
        XCTAssertEqual(summary.signatureStatus, "G")
        XCTAssertEqual(summary.signatureSigner, "signature@example.com")

        let detail = try await repo.commitDetail(hash: hash)
        XCTAssertEqual(detail.signatureStatus, "G")
        XCTAssertEqual(detail.signatureSigner, "signature@example.com")

        // Explicitly disable signing for one commit even though commit.gpgsign is true.
        try "unsigned content\n".write(to: dir.appendingPathComponent("unsigned.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["unsigned.txt"])
        let unsignedHash = try await repo.commit(message: "explicit unsigned", options: CommitOptions(sign: false))
        let unsignedDetail = try await repo.commitDetail(hash: unsignedHash)
        XCTAssertNil(unsignedDetail.signatureStatus)

        // Explicitly sign even when commit.gpgsign is disabled.
        _ = try await repo.run(["config", "commit.gpgsign", "false"])
        try "forced sign\n".write(to: dir.appendingPathComponent("forced.txt"), atomically: true, encoding: .utf8)
        try await repo.stage(["forced.txt"])
        let forcedHash = try await repo.commit(message: "forced signed", options: CommitOptions(sign: true))
        let forcedDetail = try await repo.commitDetail(hash: forcedHash)
        XCTAssertEqual(forcedDetail.signatureStatus, "G")
    }
}