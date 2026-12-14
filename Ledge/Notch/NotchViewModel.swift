import Combine
import SwiftUI

@MainActor
final class NotchViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case home
        case media
        case tools
        case shelf

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .home: "house.fill"
            case .media: "play.circle.fill"
            case .tools: "timer"
            case .shelf: "tray.full.fill"
            }
        }

        var title: String {
            switch self {
            case .home: "Home"
            case .media: "Now Playing"
            case .tools: "Timer & Clipboard"
            case .shelf: "Shelf"
            }
        }
    }

    @Published var isExpanded = false
    @Published var tab: Tab = .home
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published private(set) var activity: NotchActivity?

    /// Size of the opened panel (the black area), in points.
    let expandedSize = CGSize(width: 680, height: 200)
    /// Width added on each side of the camera housing while an alert is showing.
    let activitySideWidth: CGFloat = 62

    let battery = BatteryMonitor()
    let shelf = ShelfStore()
    let media = MediaController()
    let calendar = CalendarStore()
    let timer = TimerStore()
    let clipboard = ClipboardStore()

    private var activityTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var lastBatteryLevel: Int?

    init() {
        observeBattery()
        observeMedia()
        timer.onFinish = { [weak self] in
            self?.showActivity(.timerFinished, for: 6, evenWhenExpanded: true)
        }
    }

    // MARK: - Alerts

    func showActivity(_ activity: NotchActivity, for seconds: Double = 3, evenWhenExpanded: Bool = false) {
        guard !isExpanded || evenWhenExpanded else { return }
        activityTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.72)) {
            self.activity = activity
        }
        activityTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismissActivity()
        }
    }

    func dismissActivity() {
        activityTask?.cancel()
        activityTask = nil
        guard activity != nil else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
            activity = nil
        }
    }

    private func observeBattery() {
        // Plugged in / unplugged.
        battery.$isPluggedIn
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] pluggedIn in
                guard let self, self.battery.hasBattery else { return }
                let level = self.battery.level
                self.showActivity(pluggedIn ? .charging(level: level) : .onBattery(level: level))
            }
            .store(in: &cancellables)

        // Crossing 20%, 10% or 5% while on battery.
        battery.$level
            .removeDuplicates()
            .sink { [weak self] level in
                guard let self else { return }
                defer { self.lastBatteryLevel = level }
                guard let previous = self.lastBatteryLevel,
                      self.battery.hasBattery,
                      !self.battery.isPluggedIn,
                      [20, 10, 5].contains(where: { previous > $0 && level <= $0 })
                else { return }
                self.showActivity(.lowBattery(level: level), for: 5)
            }
            .store(in: &cancellables)
    }

    private func observeMedia() {
        // A new track started playing.
        media.$nowPlaying
            .compactMap { $0 }
            .filter(\.isPlaying)
            .removeDuplicates(by: { $0.id == $1.id })
            .dropFirst()
            .sink { [weak self] track in
                guard let self else { return }
                // Give the artwork a moment to load so the alert can show it.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(600))
                    self.showActivity(.nowPlaying(title: track.title, artist: track.artist, artwork: self.media.artwork))
                }
            }
            .store(in: &cancellables)
    }
}
