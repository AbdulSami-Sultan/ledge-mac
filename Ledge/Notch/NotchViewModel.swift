import Combine
import SwiftUI

@MainActor
final class NotchViewModel: ObservableObject {
    enum Tab: String, CaseIterable, Identifiable {
        case home
        case media
        case tools
        case convert
        case storage
        case speed
        case shelf

        var id: String { rawValue }

        var symbol: String {
            switch self {
            case .home: "house.fill"
            case .media: "play.circle.fill"
            case .tools: "timer"
            case .convert: "photo.badge.arrow.down"
            case .storage: "internaldrive.fill"
            case .speed: "speedometer"
            case .shelf: "tray.full.fill"
            }
        }

        var title: String {
            switch self {
            case .home: "Home"
            case .media: "Now Playing"
            case .tools: "Timer & Clipboard"
            case .convert: "Convert Images"
            case .storage: "Storage"
            case .speed: "Internet Speed"
            case .shelf: "Shelf"
            }
        }

        /// One line for the Settings window's Features page.
        var summary: String {
            switch self {
            case .home: "Clock, your next events and this week"
            case .media: "What's playing in Music or Spotify, with controls"
            case .tools: "A quick timer and your recent clipboard"
            case .convert: "Compress, resize or change the format of images"
            case .storage: "Disk usage, free-space trend and cleanup suggestions"
            case .speed: "Internet speed test, IP and Wi-Fi details"
            case .shelf: "Park files here and drag them out later"
            }
        }

        var tint: Color {
            switch self {
            case .home: .blue
            case .media: .pink
            case .tools: .orange
            case .convert: .purple
            case .storage: .gray
            case .speed: .cyan
            case .shelf: .indigo
            }
        }
    }

    /// Ongoing state shown beside the closed notch for as long as it lasts
    /// (unlike `NotchActivity`, which is a brief alert).
    enum LiveActivity: Equatable {
        case music
        case timer
        case speedTest
    }

    @Published var isExpanded = false
    @Published var tab: Tab = .home
    @Published var notchSize = CGSize(width: 185, height: 32)
    @Published private(set) var activity: NotchActivity?
    @Published private(set) var liveActivity: LiveActivity?
    /// The pointer is near (but not on) the closed notch.
    @Published private(set) var isPeeking = false
    @Published var showsChargingGlow = false
    /// The closed notch has had nothing to show for a few seconds; the ambient light comes on.
    @Published private(set) var isIdle = false
    /// Set when the battery drops to 20% / 10% / 5% on battery power; drives the red screen bezel.
    @Published private(set) var lowBatteryWarning: LowBatteryWarning?

    struct LowBatteryWarning: Equatable {
        let level: Int
        /// 10% or lower: faster, stronger pulse.
        var isCritical: Bool { level <= 10 }
        /// Makes repeated warnings at the same level distinct so they fire again.
        let id = UUID()
    }
    /// Images are being dragged onto the notch: offer Shelf or Convert as drop targets.
    @Published private(set) var isChoosingDrop = false

    /// Width of the closed notch's content, including any alert or live activity beside it.
    /// Extra height below the camera housing for alerts that carry a message line.
    var activityMessageHeight: CGFloat {
        if case .lowBattery = activity { return 22 }
        return 0
    }

    var closedWidth: CGFloat {
        let hasSideContent = activity != nil || liveActivity != nil
        return notchSize.width + (hasSideContent ? activitySideWidth * 2 : 0)
    }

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
    let converter = ConverterStore()
    let storage = StorageStore()
    let speed = SpeedTestStore()
    let ambient: AmbientStore

    private var activityTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var lastBatteryLevel: Int?

    init() {
        ambient = AmbientStore(calendar: calendar)
        observeBattery()
        observeMedia()
        observeLiveActivities()
        observeIdle()
        timer.onFinish = { [weak self] in
            self?.showActivity(.timerFinished, for: 6, evenWhenExpanded: true)
        }
        speed.onFinish = { [weak self] result in
            self?.showActivity(.speedTestDone(downloadMbps: result.downloadMbps), for: 5)
        }
        // Already low when Ledge starts: warn once.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard let self, self.battery.hasBattery, !self.battery.isPluggedIn, self.battery.level <= 20 else { return }
            self.warnLowBattery(level: self.battery.level)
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

    func beginDropChoice() {
        isChoosingDrop = true
    }

    func finishDropChoice(showing tab: Tab) {
        withAnimation(.snappy(duration: 0.25)) {
            self.tab = tab
            isChoosingDrop = false
        }
    }

    func cancelDropChoice() {
        isChoosingDrop = false
    }

    /// "Connect to charger" in the notch plus the red screen bezel.
    func warnLowBattery(level: Int) {
        lowBatteryWarning = LowBatteryWarning(level: level)
        showActivity(.lowBattery(level: level), for: 6)
    }

    func clearLowBatteryWarning() {
        lowBatteryWarning = nil
        if case .lowBattery = activity { dismissActivity() }
    }

    func setPeeking(_ peeking: Bool) {
        guard peeking != isPeeking else { return }
        let animation: Animation = peeking
            ? .spring(response: 0.32, dampingFraction: 0.45) // a little bounce on the way in
            : .spring(response: 0.3, dampingFraction: 0.85)
        withAnimation(animation) {
            isPeeking = peeking
        }
    }

    private func observeLiveActivities() {
        // A running speed test wins over a timer, which wins over music; each disappears when it stops.
        timer.$state
            .map { $0 != .idle }
            .removeDuplicates()
            .combineLatest(
                media.$nowPlaying.map { $0?.isPlaying == true }.removeDuplicates(),
                speed.$phase.map(\.isRunning).removeDuplicates()
            )
            .map { timerActive, musicPlaying, speedTesting -> LiveActivity? in
                if speedTesting { return .speedTest }
                if timerActive { return .timer }
                return musicPlaying ? .music : nil
            }
            .removeDuplicates()
            .sink { [weak self] live in
                withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) {
                    self?.liveActivity = live
                }
            }
            .store(in: &cancellables)

        battery.$isCharging
            .removeDuplicates()
            .sink { [weak self] charging in
                withAnimation(.easeInOut(duration: 0.4)) {
                    self?.showsChargingGlow = charging
                }
            }
            .store(in: &cancellables)
    }

    private func observeIdle() {
        $isExpanded.combineLatest($activity, $liveActivity)
            .map { expanded, activity, live in !expanded && activity == nil && live == nil }
            .combineLatest($showsChargingGlow, $lowBatteryWarning)
            .map { quiet, charging, warning in quiet && !charging && warning == nil }
            .removeDuplicates()
            .map { idle -> AnyPublisher<Bool, Never> in
                // Fade in only once things have settled, but get out of the way at once.
                idle
                    ? Just(true).delay(for: .seconds(3), scheduler: DispatchQueue.main).eraseToAnyPublisher()
                    : Just(false).eraseToAnyPublisher()
            }
            .switchToLatest()
            .sink { [weak self] idle in
                withAnimation(.easeInOut(duration: idle ? 1.5 : 0.25)) {
                    self?.isIdle = idle
                }
            }
            .store(in: &cancellables)
    }

    private func observeBattery() {
        // Plugged in / unplugged.
        battery.$isPluggedIn
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] pluggedIn in
                guard let self, self.battery.hasBattery else { return }
                let level = self.battery.level
                if pluggedIn { self.clearLowBatteryWarning() }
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
                self.warnLowBattery(level: level)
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
