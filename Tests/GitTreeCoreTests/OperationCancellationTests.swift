import XCTest
@testable import GitTreeCore

final class OperationCancellationTests: XCTestCase {
    func testCancellationTerminatesRunningGitProcess() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("GitTreeCancel-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try await GitRepositoryFactory.initialize(path: directory.path, branch: "main", readme: false)

        let cancellation = OperationCancellation()
        let started = Date()
        let task = Task { () -> Error? in
            do {
                try await GitOperationContext.$cancellation.withValue(cancellation) {
                    _ = try await GitRunner.shared.run(
                        ["-c", "alias.gitreesleep=!sleep 20", "gitreesleep"],
                        cwd: directory.path
                    )
                }
                return nil
            } catch {
                return error
            }
        }
        try await Task.sleep(nanoseconds: 500_000_000)
        cancellation.cancel()
        let error = await task.value
        XCTAssertNotNil(error)
        if let gitError = error as? GitError, case .cancelled = gitError {
            // expected
        } else {
            XCTFail("Expected GitError.cancelled, got \(String(describing: error))")
        }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }

    func testCancellationCallsRegisteredTerminator() {
        let cancellation = OperationCancellation()
        let expectation = expectation(description: "terminator called")
        cancellation.register { expectation.fulfill() }
        cancellation.cancel()
        wait(for: [expectation], timeout: 1)
        XCTAssertTrue(cancellation.isCancelled)
    }
}
