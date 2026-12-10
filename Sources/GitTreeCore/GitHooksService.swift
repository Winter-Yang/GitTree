import Foundation

public extension GitRepository {
    func hooksDirectory() async -> String {
        let result = try? await runText(["rev-parse", "--git-path", "hooks"])
        let value = (result ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { return URL(fileURLWithPath: commonDir).appendingPathComponent("hooks").path }
        if value.hasPrefix("/") { return value }
        return URL(fileURLWithPath: worktree).appendingPathComponent(value).standardizedFileURL.path
    }

    func hooks() async -> [HookInfo] {
        let directory = await hooksDirectory()
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory) else { return [] }
        return names
            .filter { !$0.hasSuffix(".sample") && !$0.hasPrefix(".") }
            .compactMap { name in
                let path = URL(fileURLWithPath: directory).appendingPathComponent(name).path
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue else { return nil }
                let attrs = try? fm.attributesOfItem(atPath: path)
                let permissions = (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
                let hasSample = fm.fileExists(atPath: path + ".sample")
                return HookInfo(
                    name: name,
                    path: path,
                    executable: permissions & 0o111 != 0,
                    hasSample: hasSample,
                    modified: attrs?[.modificationDate] as? Date
                )
            }
            .sorted { $0.name < $1.name }
    }

    func installHookSample(_ name: String) async throws {
        let directory = await hooksDirectory()
        let fm = FileManager.default
        let sample = URL(fileURLWithPath: directory).appendingPathComponent(name + ".sample")
        let destination = URL(fileURLWithPath: directory).appendingPathComponent(name)
        guard fm.fileExists(atPath: sample.path) else { throw GitError.message("没有 \(name) 示例 Hook") }
        guard !fm.fileExists(atPath: destination.path) else { throw GitError.message("Hook \(name) 已存在") }
        try fm.copyItem(at: sample, to: destination)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)
    }

    func setHookExecutable(_ name: String, executable: Bool) async throws {
        guard !name.contains("/"), !name.isEmpty else { throw GitError.message("Hook 名称无效") }
        let path = URL(fileURLWithPath: await hooksDirectory()).appendingPathComponent(name).path
        guard FileManager.default.fileExists(atPath: path) else { throw GitError.message("Hook \(name) 不存在") }
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: path)
    }
}
