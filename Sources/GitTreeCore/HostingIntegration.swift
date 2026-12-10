import Foundation

public enum HostingProvider: String, Sendable {
    case github
    case gitlab
    case bitbucket
    case unknown

    public var title: String {
        switch self {
        case .github: return "GitHub"
        case .gitlab: return "GitLab"
        case .bitbucket: return "Bitbucket"
        case .unknown: return "Git 托管"
        }
    }
}

public struct HostingRepository: Equatable, Sendable {
    public var provider: HostingProvider
    public var host: String
    public var ownerPath: String
    public var repository: String
    public var webURL: URL?

    public var fullPath: String { ownerPath + "/" + repository }
}

public enum HostingIntegration {
    public static func parse(_ remoteURL: String) -> HostingRepository? {
        let raw = remoteURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let host: String
        let path: String

        if raw.hasPrefix("git@"), let colon = raw.firstIndex(of: ":") {
            let hostStart = raw.index(raw.startIndex, offsetBy: 4)
            host = String(raw[hostStart..<colon])
            path = String(raw[raw.index(after: colon)...])
        } else if let url = URL(string: raw), let urlHost = url.host, url.scheme == "https" || url.scheme == "http" || url.scheme == "ssh" {
            host = urlHost
            path = url.path
        } else if let match = scpComponents(raw) {
            host = match.host
            path = match.path
        } else {
            return nil
        }

        var cleaned = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleaned.hasSuffix(".git") { cleaned.removeLast(4) }
        let components = cleaned.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        guard components.count >= 2 else { return nil }
        let repository = components.last!
        let owner = components.dropLast().joined(separator: "/")
        let lowerHost = host.lowercased()
        let provider: HostingProvider
        if lowerHost == "github.com" { provider = .github }
        else if lowerHost == "gitlab.com" { provider = .gitlab }
        else if lowerHost == "bitbucket.org" { provider = .bitbucket }
        else { provider = .unknown }
        let web = URL(string: "https://\(lowerHost)/\(owner)/\(repository)")
        return HostingRepository(provider: provider, host: lowerHost, ownerPath: owner, repository: repository, webURL: web)
    }

    public static func repositoryURL(_ remoteURL: String) -> URL? {
        parse(remoteURL)?.webURL
    }

    public static func pullRequestURL(remoteURL: String, base: String, head: String) -> URL? {
        guard let repo = parse(remoteURL), repo.provider != .unknown else { return nil }
        let base = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = head.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !head.isEmpty, base != head else { return nil }
        let encodedBase = base.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? base
        let encodedHead = head.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? head
        var components = URLComponents()
        components.scheme = "https"
        components.host = repo.host
        switch repo.provider {
        case .github:
            components.path = "/\(repo.ownerPath)/\(repo.repository)/compare/\(encodedBase)...\(encodedHead)"
            components.queryItems = [URLQueryItem(name: "expand", value: "1")]
        case .gitlab:
            components.path = "/\(repo.ownerPath)/\(repo.repository)/-/merge_requests/new"
            components.queryItems = [
                URLQueryItem(name: "merge_request[source_branch]", value: head),
                URLQueryItem(name: "merge_request[target_branch]", value: base)
            ]
        case .bitbucket:
            components.path = "/\(repo.ownerPath)/\(repo.repository)/pull-requests/new"
            components.queryItems = [
                URLQueryItem(name: "source", value: head),
                URLQueryItem(name: "dest", value: base)
            ]
        case .unknown:
            return nil
        }
        return components.url
    }

    private static func scpComponents(_ raw: String) -> (host: String, path: String)? {
        guard let colon = raw.firstIndex(of: ":"), let at = raw[..<colon].lastIndex(of: "@") else { return nil }
        let host = String(raw[raw.index(after: at)..<colon])
        let path = String(raw[raw.index(after: colon)...])
        guard !host.isEmpty, path.contains("/") else { return nil }
        return (host, path)
    }
}
