import Foundation

/// The time the scan's following of the text goes by: when it changes pages
/// (`DocumentViewSync`) and the steps of its easing (`ZoomableImageView.FollowEaser`). The
/// real clock in the app (`RealClock`); in tests a clock moved on by hand, so the timing is
/// tested without waiting.
@MainActor
protocol SyncClock: AnyObject {
    /// The time since a fixed moment.
    var now: Duration { get }
    /// Waits `duration` (throws when the task is cancelled).
    func sleep(for duration: Duration) async throws
    /// Calls `frame` on every frame (about 120 times a second) until the returned stop is called.
    func everyFrame(_ frame: @escaping () -> Void) -> () -> Void
}

/// The real time: `ContinuousClock`, and a timer for the frames.
@MainActor
final class RealClock: SyncClock {
    static let shared = RealClock()
    private let start = ContinuousClock.now

    var now: Duration { ContinuousClock.now - start }

    func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }

    func everyFrame(_ frame: @escaping () -> Void) -> () -> Void {
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { _ in
            MainActor.assumeIsolated { frame() }
        }
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }
}

extension Duration {
    /// In seconds, as a `Double`.
    var seconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
