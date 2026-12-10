import Darwin
import XCTest
import Foundation
@testable import GitTreeCore

final class LFSLockTests: XCTestCase {
    func testLockAndUnlockAgainstMockServer() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeLFSLock-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try await GitRepositoryFactory.initialize(path: dir.path, branch: "main", readme: false)
        let (repo, _) = try await GitRepository.open(path: dir.path)
        guard await repo.lfsVersion() != nil else { throw XCTSkip("git-lfs is not installed") }
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") || FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/python3") else {
            throw XCTSkip("python3 is not available")
        }
        _ = try await repo.run(["config", "user.name", "Lock User"])
        _ = try await repo.run(["config", "user.email", "lock@example.com"])

        let port = Int.random(in: 48000...53000)
        let server = try await MockLFSServer(port: port)
        defer { server.stop() }

        try await repo.lfsInstallLocal()
        try await repo.run(["config", "lfs.url", "http://127.0.0.1:\(port)/"])
        try await repo.lfsTrack("*.bin")
        try Data([0, 1, 2, 3, 4]).write(to: dir.appendingPathComponent("asset.bin"))
        try await repo.stage([".gitattributes", "asset.bin"])
        _ = try await repo.commit(message: "add lfs asset")

        var locks = try await repo.lfsLocks()
        XCTAssertTrue(locks.isEmpty)

        try await repo.lfsLock(path: "asset.bin")
        locks = try await repo.lfsLocks()
        XCTAssertEqual(locks.count, 1)
        XCTAssertEqual(locks[0].path, "asset.bin")

        let result = try await repo.lfsUnlock(path: "asset.bin")
        XCTAssertTrue(result.ok, result.message)
        locks = try await repo.lfsLocks()
        XCTAssertTrue(locks.isEmpty)
    }
}

private final class MockLFSServer {
    private let process = Process()
    private let scriptURL: URL

    init(port: Int) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeMockLFS-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        scriptURL = directory.appendingPathComponent("server.py")
        let script = """
import json, sys
from http.server import BaseHTTPRequestHandler, HTTPServer
from datetime import datetime, timezone
locks = []
class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def send_json(self, code, obj):
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)
    def do_GET(self):
        if self.path.startswith("/locks"):
            self.send_json(200, {"locks": locks, "next_cursor": ""})
        else:
            self.send_json(404, {})
    def do_POST(self):
        n = int(self.headers.get("Content-Length", "0") or "0")
        try:
            payload = json.loads(self.rfile.read(n) or b"{}")
        except Exception:
            payload = {}
        now = datetime.now(timezone.utc).isoformat()
        if self.path == "/locks/verify":
            self.send_json(200, {"ours": [], "theirs": []})
        elif self.path == "/locks":
            lock = {"id": str(len(locks) + 1), "path": payload.get("path", ""), "locked_at": now, "owner": {"name": "tester"}}
            locks.append(lock)
            self.send_json(201, {"lock": lock})
        elif self.path.startswith("/locks/") and self.path.endswith("/unlock"):
            lid = self.path.split("/")[2]
            lock = next((item for item in locks if item["id"] == lid), None)
            locks[:] = [item for item in locks if item["id"] != lid]
            self.send_json(200, {"lock": lock})
        else:
            self.send_json(404, {})
HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
"""
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["python3", scriptURL.path, "\(port)"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        let deadline = Date().addingTimeInterval(6)
        var ready = false
        while Date() < deadline {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/locks")!)
            request.timeoutInterval = 0.5
            if let (_, response) = try? await URLSession.shared.data(for: request),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                ready = true
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        if !ready { stop(); throw GitError.message("模拟 LFS 服务没有启动") }
    }

    func stop() {
        guard process.isRunning else { return }
        // Do not call waitUntilExit: Foundation can deadlock waiting for a
        // child that the test runner has already observed. SIGKILL is enough
        // for this stateless mock server; the process is reaped asynchronously.
        kill(process.processIdentifier, SIGKILL)
    }
}