import XCTest
@testable import GitTreeCore

final class SSHConfigurationTests: XCTestCase {
    func testSSHCommandQuotesKeyPath() {
        XCTAssertEqual(
            GitRunner.sshCommand(forKeyPath: "/tmp/my key"),
            "ssh -i '/tmp/my key' -o IdentitiesOnly=yes"
        )
        XCTAssertEqual(
            GitRunner.sshCommand(forKeyPath: "/tmp/it's key"),
            "ssh -i '/tmp/it'\\''s key' -o IdentitiesOnly=yes"
        )
        XCTAssertNil(GitRunner.sshCommand(forKeyPath: "   "))
    }
}
