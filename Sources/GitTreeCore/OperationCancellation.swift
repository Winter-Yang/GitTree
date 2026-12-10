import Foundation

/// Shared cancellation state for one UI operation. Git processes register a
/// termination closure so the operation centre can stop long-running commands.
public enum GitOperationContext {
    @TaskLocal public static var cancellation: OperationCancellation?
}

public final class OperationCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var registrations: [UUID: @Sendable () -> Void] = [:]

    public init() {}

    public var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    @discardableResult
    public func register(_ terminate: @escaping @Sendable () -> Void) -> UUID {
        let id = UUID()
        lock.lock()
        if cancelled {
            lock.unlock()
            terminate()
            return id
        }
        registrations[id] = terminate
        lock.unlock()
        return id
    }

    public func unregister(_ id: UUID) {
        lock.lock()
        registrations[id] = nil
        lock.unlock()
    }

    public func cancel() {
        lock.lock()
        guard !cancelled else {
            lock.unlock()
            return
        }
        cancelled = true
        let closures = Array(registrations.values)
        registrations.removeAll()
        lock.unlock()
        closures.forEach { $0() }
    }
}
