import Foundation

/// Supplies an SSH askpass helper that displays a native dialog for key
/// passphrases/passwords. The secret is only printed to ssh's stdin pipe; it is
/// never written to disk, logs, or the app's state.
public enum SSHAskPass {
    private static let lock = NSLock()
    private static var cachedPath: String?

    public static func path() -> String? {
        lock.lock()
        defer { lock.unlock() }
        let directory = FileManager.default.temporaryDirectory
        let url = directory.appendingPathComponent("GitTreeSSHAskPass-\(getuid()).sh")
        let script = """
        #!/bin/sh
        case "$1" in
          *[Pp]assphrase*|*[Pp]assword*) ;;
          *) exit 1 ;;
        esac
        osascript <<'APPLESCRIPT'
        try
          set answer to display dialog "GitTree 需要 SSH 私钥或登录密码。密码只会传给 ssh，不会保存。" default answer "" with hidden answer buttons {"取消", "确定"} default button "确定" with title "GitTree SSH"
          return text returned of answer
        on error number -128
          return ""
        end try
        APPLESCRIPT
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

    public static func environment(enabled: Bool) -> [String: String] {
        guard enabled, let path = path() else { return [:] }
        return [
            "SSH_ASKPASS": path,
            "SSH_ASKPASS_REQUIRE": "force",
            "DISPLAY": ":0"
        ]
    }
}
