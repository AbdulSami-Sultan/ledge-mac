import AppKit

/// A single countdown timer that can be paused, extended and reset.
@MainActor
final class TimerStore: ObservableObject {
    enum State: Equatable {
        case idle
        case running(end: Date)
        case paused(remaining: TimeInterval)
    }

    @Published private(set) var state: State = .idle
    /// Total length of the current countdown, used for the progress ring.
    @Published private(set) var duration: TimeInterval = 0

    /// Called when a countdown reaches zero.
    var onFinish: (() -> Void)?

    private var timer: Timer?

    func start(minutes: Int) {
        duration = TimeInterval(minutes * 60)
        run(for: duration)
    }

    func add(minutes: Int) {
        let extra = TimeInterval(minutes * 60)
        switch state {
        case .idle:
            start(minutes: minutes)
        case .running:
            duration += extra
            run(for: remaining(at: Date()) + extra)
        case .paused(let remaining):
            duration += extra
            state = .paused(remaining: remaining + extra)
        }
    }

    func pause() {
        guard case .running = state else { return }
        timer?.invalidate()
        state = .paused(remaining: remaining(at: Date()))
    }

    func resume() {
        guard case .paused(let remaining) = state else { return }
        run(for: remaining)
    }

    func reset() {
        timer?.invalidate()
        state = .idle
        duration = 0
    }

    func remaining(at date: Date) -> TimeInterval {
        switch state {
        case .idle: 0
        case .running(let end): max(0, end.timeIntervalSince(date))
        case .paused(let remaining): remaining
        }
    }

    private func run(for seconds: TimeInterval) {
        timer?.invalidate()
        let end = Date().addingTimeInterval(seconds)
        state = .running(end: end)
        let timer = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func finish() {
        reset()
        NSSound(named: "Glass")?.play()
        onFinish?()
    }
}
