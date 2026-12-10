import XCTest
@testable import GitTreeCore

final class CredentialSelectionTests: XCTestCase {
    func testPreferredAccountUsesDefaultThenFirst() {
        let first = CredentialAccount(host: "example.com", username: "first")
        let second = CredentialAccount(host: "example.com", username: "second")
        let accounts = [first, second]
        XCTAssertEqual(CredentialSelection.preferredAccount(for: "example.com", accounts: accounts, defaults: [:])?.username, "first")
        XCTAssertEqual(CredentialSelection.preferredAccount(for: "EXAMPLE.com", accounts: accounts, defaults: ["example.com": "second"])?.username, "second")
        XCTAssertEqual(CredentialSelection.preferredAccount(for: "example.com", accounts: accounts, defaults: ["example.com": "missing"])?.username, "first")
        XCTAssertNil(CredentialSelection.preferredAccount(for: "other.com", accounts: accounts, defaults: [:]))
    }
}
