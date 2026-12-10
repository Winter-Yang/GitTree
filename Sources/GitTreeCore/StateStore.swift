import Foundation

public final class StateStore: @unchecked Sendable {
    public static let shared = StateStore()

    public private(set) var state: PersistedState
    private let fileURL: URL
    private let queue = DispatchQueue(label: "com.gittree.state", qos: .utility)

    private init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let directory = support.appendingPathComponent("GitTree", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("state.json")
        state = PersistedState()
        load()
    }

    public var applicationSupportDirectory: URL {
        fileURL.deletingLastPathComponent()
    }

    public var stateFileURL: URL { fileURL }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(PersistedState.self, from: data) {
            state = decoded
        }
    }

    public func mutate(_ body: (inout PersistedState) -> Void) {
        body(&state)
        save()
    }

    public func save() {
        let snapshot = state
        let url = fileURL
        queue.async {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    public func flush() {
        queue.sync {}
    }
}
