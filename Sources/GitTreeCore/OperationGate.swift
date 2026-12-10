import Foundation

/// Serializes mutating operations per repository. Git index/HEAD writes for the
/// same shared repository must not overlap, even when triggered from different
/// worktrees.
public actor OperationGate {
    public static let shared = OperationGate()

    private var busy = Set<String>()
    private var waiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    public init() {}

    public func acquire(_ key: String) async {
        if busy.insert(key).inserted { return }
        await withCheckedContinuation { continuation in
            waiters[key, default: []].append(continuation)
        }
    }

    public func release(_ key: String) {
        if var queue = waiters[key], !queue.isEmpty {
            let next = queue.removeFirst()
            if queue.isEmpty {
                waiters[key] = nil
            } else {
                waiters[key] = queue
            }
            next.resume()
        } else {
            busy.remove(key)
        }
    }
}
