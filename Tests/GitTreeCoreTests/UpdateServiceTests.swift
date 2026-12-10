import XCTest
@testable import GitTreeCore

final class UpdateServiceTests: XCTestCase {
    func testVersionComparison() {
        XCTAssertEqual(UpdateService.compareVersions("0.1.0", "0.1.0"), 0)
        XCTAssertEqual(UpdateService.compareVersions("v0.2.0", "0.1.9"), 1)
        XCTAssertEqual(UpdateService.compareVersions("1.0", "1.0.0"), 0)
        XCTAssertEqual(UpdateService.compareVersions("1.0.0-beta.1", "1.0.0"), -1)
        XCTAssertEqual(UpdateService.compareVersions("1.0.0-beta.2", "1.0.0-beta.1"), 1)
        XCTAssertEqual(UpdateService.compareVersions("1.10.0", "1.9.0"), 1)
    }

    func testParseStableReleaseWithDMG() throws {
        let json = """
        {
          "tag_name": "v0.2.0",
          "name": "GitTree 0.2.0",
          "body": "Better rebase UI",
          "html_url": "https://github.com/Winter-Yang/GitTree/releases/tag/v0.2.0",
          "draft": false,
          "prerelease": false,
          "assets": [
            {"name": "GitTree.dmg", "browser_download_url": "https://example.com/GitTree.dmg"},
            {"name": "notes.txt", "browser_download_url": "https://example.com/notes.txt"}
          ]
        }
        """
        let check = try UpdateService.parse(data: Data(json.utf8), currentVersion: "0.1.0")
        guard case .available(let release) = check else { return XCTFail("expected available") }
        XCTAssertEqual(release.version, "0.2.0")
        XCTAssertEqual(release.name, "GitTree 0.2.0")
        XCTAssertEqual(release.notes, "Better rebase UI")
        XCTAssertEqual(release.downloadURL?.lastPathComponent, "GitTree.dmg")
    }

    func testParseSameVersionIsUpToDate() throws {
        let json = """
        {"tag_name":"0.1.0","name":"GitTree 0.1.0","body":"","html_url":"https://example.com","draft":false,"prerelease":false,"assets":[]}
        """
        let check = try UpdateService.parse(data: Data(json.utf8), currentVersion: "0.1.0")
        XCTAssertEqual(check, .upToDate(current: "0.1.0"))
    }

    func testParseChannelSelection() throws {
        let json = """
        [
          {"tag_name":"v0.1.1","name":"Stable","body":"","html_url":"https://example.com/stable","draft":false,"prerelease":false,"assets":[]},
          {"tag_name":"v0.2.0-beta.1","name":"Beta","body":"","html_url":"https://example.com/beta","draft":false,"prerelease":true,"assets":[]}
        ]
        """
        let stable = try UpdateService.parse(data: Data(json.utf8), currentVersion: "0.0.9", channel: "stable")
        guard case .available(let stableRelease) = stable else { return XCTFail("stable missing") }
        XCTAssertEqual(stableRelease.version, "0.1.1")
        let beta = try UpdateService.parse(data: Data(json.utf8), currentVersion: "0.0.9", channel: "beta")
        guard case .available(let betaRelease) = beta else { return XCTFail("beta missing") }
        XCTAssertEqual(betaRelease.version, "0.2.0-beta.1")
    }
}
