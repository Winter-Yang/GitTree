import XCTest
@testable import GitTreeCore

final class OperationGateTests: XCTestCase {
    func testOperationsForKeyAreSerialized() async {
        let gate = OperationGate()
        let tracker = IntervalTracker()
        async let first: Void = run(gate: gate, tracker: tracker, id: 1)
        async let second: Void = run(gate: gate, tracker: tracker, id: 2)
        async let third: Void = run(gate: gate, tracker: tracker, id: 3)
        _ = await (first, second, third)
        XCTAssertEqual(tracker.maxConcurrent, 1)
        XCTAssertEqual(tracker.starts.count, 3)
    }

    func testDifferentKeysRunConcurrently() async {
        let gate = OperationGate()
        let tracker = IntervalTracker()
        async let first: Void = run(gate: gate, tracker: tracker, id: 1, key: "a")
        async let second: Void = run(gate: gate, tracker: tracker, id: 2, key: "b")
        _ = await (first, second)
        XCTAssertEqual(tracker.maxConcurrent, 2)
    }

    private func run(gate: OperationGate, tracker: IntervalTracker, id: Int, key: String = "repo") async {
        await gate.acquire(key)
        tracker.start()
        try? await Task.sleep(nanoseconds: 120_000_000)
        tracker.end()
        await gate.release(key)
    }
}

private final class IntervalTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private(set) var maxConcurrent = 0
    private(set) var starts: [Int] = []

    func start() {
        lock.lock()
        active += 1
        starts.append(active)
        maxConcurrent = max(maxConcurrent, active)
        lock.unlock()
    }

    func end() {
        lock.lock()
        active -= 1
        lock.unlock()
    }
}
