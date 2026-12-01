import Foundation
@testable import Scanman

/// A clock for tests that only moves when told (`advance`, `stepFrames`): sleepers whose time
/// has come are woken, and the frames are called, without waiting for real time.
@MainActor
final class ManualClock: SyncClock {
    private(set) var now: Duration = .zero
    private var sleepers: [UUID: (deadline: Duration, continuation: CheckedContinuation<Void, Error>)] = [:]
    private var frames: [UUID: () -> Void] = [:]

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        let deadline = now + duration
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                } else {
                    sleepers[id] = (deadline, continuation)
                }
            }
        } onCancel: {
            Task { @MainActor in self.wake(id, throwing: CancellationError()) }
        }
    }

    func everyFrame(_ frame: @escaping () -> Void) -> () -> Void {
        let id = UUID()
        frames[id] = frame
        return { [weak self] in MainActor.assumeIsolated { self?.frames[id] = nil } }
    }

    /// Whether frames are being asked for (something is easing).
    var hasFrames: Bool { !frames.isEmpty }

    /// Moves the time on by `duration`, wakes the sleepers whose time has come, and lets the
    /// tasks they wake run. Tasks started just before get to go to sleep first.
    func advance(by duration: Duration) async {
        await settle()
        now += duration
        for (id, sleeper) in sleepers where sleeper.deadline <= now { wake(id, throwing: nil) }
        await settle()
    }

    /// Moves the time on frame by frame (1/120 s each), calling the frames each time.
    func stepFrames(_ count: Int, each: () -> Void = {}) {
        for _ in 0..<count {
            now += .nanoseconds(1_000_000_000 / 120)
            for frame in Array(frames.values) { frame() }
            each()
        }
    }

    /// Lets tasks that are ready run (main-actor tasks woken or cancelled just now).
    func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    private func wake(_ id: UUID, throwing error: Error?) {
        guard let sleeper = sleepers.removeValue(forKey: id) else { return }
        if let error { sleeper.continuation.resume(throwing: error) } else { sleeper.continuation.resume() }
    }
}
