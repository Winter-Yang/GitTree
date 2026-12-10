import Foundation
import CoreServices

public struct FileSystemChange: Sendable {
    public var refsChanged: Bool
    public var indexChanged: Bool
    public var worktreeChanged: Bool
    public init(refsChanged: Bool = false, indexChanged: Bool = false, worktreeChanged: Bool = false) {
        self.refsChanged = refsChanged
        self.indexChanged = indexChanged
        self.worktreeChanged = worktreeChanged
    }
    public var isEmpty: Bool { !refsChanged && !indexChanged && !worktreeChanged }
}

/// Watches the common Git directory and every checkout of a repository using
/// FSEvents. Events are debounced and classified so the UI can refresh only the
/// affected parts of its state.
public final class RepositoryWatcher: @unchecked Sendable {
    public typealias Handler = @Sendable (FileSystemChange) -> Void

    private var stream: FSEventStreamRef?
    private let paths: [String]
    private let handler: Handler
    private let queue = DispatchQueue(label: "com.gittree.repository-watcher", qos: .utility)
    private let lock = NSLock()
    private var pending = FileSystemChange()
    private var debounceWorkItem: DispatchWorkItem?
    private var started = false
    private var stopped = false

    private static let ignoredSegments: [String] = [
        "/.git/objects/",
        "/.git/lfs/",
        "/.git/modules/",
        "/node_modules/",
        "/.build/",
        "/build/",
        "/dist/",
        "/release/",
        "/target/",
        "/Pods/",
        "/DerivedData/",
        "/.next/",
        "/.nuxt/",
        "/.swiftpm/"
    ]

    public init(paths: [String], handler: @escaping Handler) {
        self.paths = Array(Set(paths.filter { FileManager.default.fileExists(atPath: $0) })).sorted()
        self.handler = handler
    }

    deinit {
        stop()
    }

    public func start() {
        lock.lock()
        guard !started else {
            lock.unlock()
            return
        }
        started = true
        stopped = false
        lock.unlock()
        guard !paths.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )
        let callback: FSEventStreamCallback = { _, info, _, eventPaths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<RepositoryWatcher>.fromOpaque(info).takeUnretainedValue()
            let changed = unsafeBitCast(eventPaths, to: NSArray.self) as? [String] ?? []
            watcher.receive(paths: changed)
        }
        let flags = UInt32(
            kFSEventStreamCreateFlagUseCFTypes |
            kFSEventStreamCreateFlagFileEvents |
            kFSEventStreamCreateFlagNoDefer
        )
        guard let stream = FSEventStreamCreate(
            nil,
            callback,
            &context,
            paths as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            0.18,
            flags
        ) else {
            return
        }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
    }

    public func stop() {
        lock.lock()
        guard started, !stopped else {
            lock.unlock()
            return
        }
        stopped = true
        let stream = self.stream
        self.stream = nil
        debounceWorkItem?.cancel()
        debounceWorkItem = nil
        pending = FileSystemChange()
        lock.unlock()
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    private func receive(paths changedPaths: [String]) {
        var newChange = FileSystemChange()
        for rawPath in changedPaths {
            let path = rawPath.hasSuffix("/") && rawPath.count > 1 ? String(rawPath.dropLast()) : rawPath
            if Self.ignoredSegments.contains(where: { path.contains($0) }) {
                continue
            }
            if path.contains("/.git/") || path.hasSuffix("/.git") {
                if path.hasSuffix("/index") {
                    newChange.indexChanged = true
                } else {
                    newChange.refsChanged = true
                }
            } else {
                newChange.worktreeChanged = true
            }
        }
        guard !newChange.isEmpty else { return }
        lock.lock()
        pending.refsChanged = pending.refsChanged || newChange.refsChanged
        pending.indexChanged = pending.indexChanged || newChange.indexChanged
        pending.worktreeChanged = pending.worktreeChanged || newChange.worktreeChanged
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let change = self.pending
            self.pending = FileSystemChange()
            self.debounceWorkItem = nil
            self.lock.unlock()
            if !change.isEmpty { self.handler(change) }
        }
        debounceWorkItem = workItem
        lock.unlock()
        queue.asyncAfter(deadline: .now() + 0.35, execute: workItem)
    }
}
