import Foundation

public struct GitCredential: Sendable {
    public var host: String
    public var username: String
    public var password: String
    public init(host: String, username: String, password: String) {
        self.host = host
        self.username = username
        self.password = password
    }
}

/// Supplies one HTTPS credential to Git processes in the current task. The
/// credential is injected through an askpass helper and environment variables;
/// it is never written into repository config or logs.
public enum GitCredentialContext {
    @TaskLocal public static var credential: GitCredential?
}

enum GitAskPass {
    private static let lock = NSLock()
    private static var cachedPath: String?

    static func path() -> String? {
        lock.lock()
        defer { lock.unlock() }
        let directory = FileManager.default.temporaryDirectory
        let url = directory.appendingPathComponent("GitTreeAskPass-\(getuid()).sh")
        let script = """
        #!/bin/sh
        [ -n "$GITTREE_GIT_HOST" ] || exit 0
        case "$1" in
          *"://$GITTREE_GIT_HOST"*|*"@$GITTREE_GIT_HOST"*) ;;
          *) exit 0 ;;
        esac
        case "$1" in
          *[Uu]sername*) printf '%s\n' "$GITTREE_GIT_USERNAME" ;;
          *) printf '%s\n' "$GITTREE_GIT_PASSWORD" ;;
        esac
        """
        if let cachedPath,
           FileManager.default.isExecutableFile(atPath: cachedPath),
           (try? String(contentsOfFile: cachedPath, encoding: .utf8)) == script {
            return cachedPath
        }
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            cachedPath = url.path
            return url.path
        } catch {
            return nil
        }
    }

    static func environment(for credential: GitCredential) -> [String: String] {
        guard let path = path() else { return [:] }
        return [
            "GIT_ASKPASS": path,
            "GIT_ASKPASS_REQUIRE": "force",
            "GIT_TERMINAL_PROMPT": "0",
            "GITTREE_GIT_HOST": credential.host,
            "GITTREE_GIT_USERNAME": credential.username,
            "GITTREE_GIT_PASSWORD": credential.password
        ]
    }

    static func environment() -> [String: String] {
        guard let credential = GitCredentialContext.credential else { return [:] }
        return environment(for: credential)
    }
}

public enum CredentialSelection {
    public static func preferredAccount(for host: String, accounts: [CredentialAccount], defaults: [String: String]) -> CredentialAccount? {
        let normalized = host.lowercased()
        if let username = defaults[normalized],
           let match = accounts.first(where: { $0.host.lowercased() == normalized && $0.username == username }) {
            return match
        }
        return accounts.first(where: { $0.host.lowercased() == normalized })
    }
}
