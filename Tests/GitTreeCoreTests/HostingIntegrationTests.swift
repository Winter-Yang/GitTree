import XCTest
@testable import GitTreeCore

final class HostingIntegrationTests: XCTestCase {
    func testParseGitHubHTTPSAndSSH() {
        let https = HostingIntegration.parse("https://github.com/owner/repo.git")
        XCTAssertEqual(https?.provider, .github)
        XCTAssertEqual(https?.fullPath, "owner/repo")
        XCTAssertEqual(https?.webURL?.absoluteString, "https://github.com/owner/repo")

        let ssh = HostingIntegration.parse("git@github.com:owner/repo.git")
        XCTAssertEqual(ssh?.provider, .github)
        XCTAssertEqual(ssh?.fullPath, "owner/repo")

        let sshURL = HostingIntegration.parse("ssh://git@github.com/owner/repo.git")
        XCTAssertEqual(sshURL?.provider, .github)
    }

    func testGitHubPullRequestURL() {
        let url = HostingIntegration.pullRequestURL(remoteURL: "https://github.com/owner/repo.git", base: "main", head: "feature/login")
        XCTAssertEqual(url?.absoluteString, "https://github.com/owner/repo/compare/main...feature/login?expand=1")
    }

    func testGitLabNestedGroupAndQuery() throws {
        let repo = HostingIntegration.parse("git@gitlab.com:group/sub/repo.git")
        XCTAssertEqual(repo?.provider, .gitlab)
        XCTAssertEqual(repo?.ownerPath, "group/sub")
        XCTAssertEqual(repo?.repository, "repo")
        let url = try XCTUnwrap(HostingIntegration.pullRequestURL(remoteURL: "git@gitlab.com:group/sub/repo.git", base: "main", head: "feature/x"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/group/sub/repo/-/merge_requests/new")
        XCTAssertTrue(components.queryItems?.contains(URLQueryItem(name: "merge_request[source_branch]", value: "feature/x")) == true)
    }

    func testBitbucketPullRequestURL() throws {
        let url = try XCTUnwrap(HostingIntegration.pullRequestURL(remoteURL: "https://bitbucket.org/team/repo.git", base: "develop", head: "feature"))
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.path, "/team/repo/pull-requests/new")
        XCTAssertTrue(components.queryItems?.contains(URLQueryItem(name: "source", value: "feature")) == true)
        XCTAssertTrue(components.queryItems?.contains(URLQueryItem(name: "dest", value: "develop")) == true)
    }

    func testUnknownProviderHasNoPullRequestURL() {
        XCTAssertEqual(HostingIntegration.parse("https://git.example.com/team/repo.git")?.provider, .unknown)
        XCTAssertNil(HostingIntegration.pullRequestURL(remoteURL: "https://git.example.com/team/repo.git", base: "main", head: "feature"))
    }
}
