import Foundation

public enum ArchiveFormat: String, CaseIterable, Sendable {
    case zip
    case tarGz = "tar.gz"

    public var fileExtension: String {
        switch self {
        case .zip: return "zip"
        case .tarGz: return "tar.gz"
        }
    }

    public var title: String {
        switch self {
        case .zip: return "ZIP"
        case .tarGz: return "tar.gz"
        }
    }
}

public extension GitRepository {
    func exportArchive(commit: String, format: ArchiveFormat, destination: String) async throws {
        let result = try await run(["archive", "--format=\(format.rawValue == "tar.gz" ? "tar.gz" : "zip")", "-o", destination, commit], timeout: 300)
        guard result.exitCode == 0 else {
            throw GitError.commandFailed(command: "git archive", code: result.exitCode, stderr: result.stderr)
        }
        guard FileManager.default.fileExists(atPath: destination) else {
            throw GitError.message("归档文件没有生成")
        }
    }
}
