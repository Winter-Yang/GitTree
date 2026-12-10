import Foundation

public struct UpdateRelease: Sendable, Equatable {
    public var version: String
    public var name: String
    public var notes: String
    public var pageURL: URL?
    public var downloadURL: URL?
    public init(version: String, name: String, notes: String, pageURL: URL?, downloadURL: URL?) {
        self.version = version
        self.name = name
        self.notes = notes
        self.pageURL = pageURL
        self.downloadURL = downloadURL
    }
}

public enum UpdateCheck: Sendable, Equatable {
    case upToDate(current: String)
    case available(UpdateRelease)
    case noReleases
    case failed(String)
}

public enum UpdateService {
    public static let repository = "Winter-Yang/GitTree"

    public static func endpoint(channel: String) -> URL {
        if channel == "beta" {
            return URL(string: "https://api.github.com/repos/\(repository)/releases?per_page=10")!
        }
        return URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }

    public static func check(currentVersion: String, channel: String = "stable", endpoint: URL? = nil, session: URLSession = .shared) async -> UpdateCheck {
        let url = endpoint ?? self.endpoint(channel: channel)
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("GitTree", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { return .failed("更新服务器没有返回有效响应") }
            if http.statusCode == 404 { return .noReleases }
            guard http.statusCode == 200 else { return .failed("更新检查失败（HTTP \(http.statusCode)）") }
            return try parse(data: data, currentVersion: currentVersion, channel: channel)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    public static func parse(data: Data, currentVersion: String, channel: String = "stable") throws -> UpdateCheck {
        let decoder = JSONDecoder()
        var releases: [GitHubRelease]
        if let single = try? decoder.decode(GitHubRelease.self, from: data) {
            releases = [single]
        } else {
            releases = try decoder.decode([GitHubRelease].self, from: data)
        }
        releases = releases.filter { !$0.draft }
        if channel != "beta" {
            releases = releases.filter { !$0.prerelease }
        }
        guard var release = releases.first else { return .noReleases }
        if channel == "beta" {
            release = releases.max { compareVersions($0.version, $1.version) < 0 } ?? release
        }
        let version = normalizedVersion(release.version)
        let current = normalizedVersion(currentVersion)
        guard compareVersions(version, current) > 0 else { return .upToDate(current: current) }
        let download = release.assets.first { $0.name.lowercased().hasSuffix(".dmg") }
            ?? release.assets.first { $0.name.lowercased().hasSuffix(".zip") }
        return .available(UpdateRelease(
            version: version,
            name: release.name?.isEmpty == false ? release.name! : "GitTree \(version)",
            notes: release.body ?? "",
            pageURL: release.pageURL.flatMap(URL.init(string:)),
            downloadURL: download.flatMap { URL(string: $0.downloadURL) } ?? release.pageURL.flatMap(URL.init(string:))
        ))
    }

    public static func compareVersions(_ lhs: String, _ rhs: String) -> Int {
        let left = splitVersion(normalizedVersion(lhs))
        let right = splitVersion(normalizedVersion(rhs))
        for index in 0..<max(left.core.count, right.core.count) {
            let l = index < left.core.count ? left.core[index] : 0
            let r = index < right.core.count ? right.core[index] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        if left.pre.isEmpty && right.pre.isEmpty { return 0 }
        if left.pre.isEmpty { return 1 }
        if right.pre.isEmpty { return -1 }
        for index in 0..<max(left.pre.count, right.pre.count) {
            if index >= left.pre.count { return -1 }
            if index >= right.pre.count { return 1 }
            let l = left.pre[index]
            let r = right.pre[index]
            let ln = Int(l), rn = Int(r)
            if let ln, let rn {
                if ln != rn { return ln < rn ? -1 : 1 }
            } else if l != r {
                return l < r ? -1 : 1
            }
        }
        return 0
    }

    public static func normalizedVersion(_ version: String) -> String {
        var value = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("v") || value.hasPrefix("V") { value.removeFirst() }
        return value
    }

    private static func splitVersion(_ version: String) -> (core: [Int], pre: [String]) {
        let parts = version.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let core = parts[0].split(separator: ".").map { Int($0) ?? 0 }
        let pre = parts.count > 1 ? parts[1].split(separator: ".").map(String.init) : []
        return (core, pre)
    }

    private struct GitHubRelease: Decodable {
        var version: String
        var name: String?
        var body: String?
        var pageURL: String?
        var assets: [GitHubAsset]
        var draft: Bool
        var prerelease: Bool

        enum CodingKeys: String, CodingKey {
            case version = "tag_name"
            case name
            case body
            case pageURL = "html_url"
            case assets
            case draft
            case prerelease
        }
    }

    private struct GitHubAsset: Decodable {
        var name: String
        var downloadURL: String
        enum CodingKeys: String, CodingKey {
            case name
            case downloadURL = "browser_download_url"
        }
    }
}
