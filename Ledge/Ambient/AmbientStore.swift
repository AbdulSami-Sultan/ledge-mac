import AppKit
import Combine
import SwiftUI

/// Chooses the light for the idle notch: a nearby holiday, otherwise the time of day.
@MainActor
final class AmbientStore: ObservableObject {
    @Published private(set) var scene: AmbientScene?
    /// Shown right away from Settings, without waiting for the notch to be idle.
    @Published private(set) var preview: AmbientScene?
    /// False while the display sleeps, or when motion should be avoided: the light then holds still.
    @Published private(set) var isAnimated = true

    @Published var isEnabled: Bool { didSet { save(isEnabled, "AmbientEnabled"); update() } }
    @Published var showsHolidays: Bool { didSet { save(showsHolidays, "AmbientHolidays"); update() } }
    @Published var followsTimeOfDay: Bool { didSet { save(followsTimeOfDay, "AmbientTimeOfDay"); update() } }
    /// 0.3...1
    @Published var brightness: Double { didSet { save(brightness, "AmbientBrightness") } }
    @Published private(set) var hiddenHolidays: Set<Holiday>

    private let calendar: CalendarStore
    private var calendarHoliday: String?
    private var isDisplayAsleep = false
    private var timer: Timer?
    private var previewTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(calendar: CalendarStore) {
        self.calendar = calendar
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["AmbientEnabled": true, "AmbientHolidays": true, "AmbientTimeOfDay": true, "AmbientBrightness": 0.8])
        isEnabled = defaults.bool(forKey: "AmbientEnabled")
        showsHolidays = defaults.bool(forKey: "AmbientHolidays")
        followsTimeOfDay = defaults.bool(forKey: "AmbientTimeOfDay")
        brightness = min(max(defaults.double(forKey: "AmbientBrightness"), 0.3), 1)
        hiddenHolidays = Set((defaults.stringArray(forKey: "AmbientHiddenHolidays") ?? []).compactMap(Holiday.init))

        calendar.$holiday
            .removeDuplicates()
            .sink { [weak self] title in
                self?.calendarHoliday = title
                self?.update()
            }
            .store(in: &cancellables)

        // Once a minute is enough to catch a new part of the day or a new date.
        let timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        timer.tolerance = 15
        self.timer = timer

        let workspace = NSWorkspace.shared.notificationCenter
        workspace.publisher(for: NSWorkspace.screensDidSleepNotification)
            .sink { [weak self] _ in self?.setDisplayAsleep(true) }
            .store(in: &cancellables)
        workspace.publisher(for: NSWorkspace.screensDidWakeNotification)
            .sink { [weak self] _ in self?.setDisplayAsleep(false) }
            .store(in: &cancellables)
        workspace.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .sink { [weak self] _ in self?.updateMotion() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateMotion() }
            .store(in: &cancellables)

        updateMotion()
        update()
    }

    func isShown(_ holiday: Holiday) -> Bool { !hiddenHolidays.contains(holiday) }

    func setShown(_ holiday: Holiday, _ shown: Bool) {
        if shown { hiddenHolidays.remove(holiday) } else { hiddenHolidays.insert(holiday) }
        save(hiddenHolidays.map(\.rawValue).sorted(), "AmbientHiddenHolidays")
        update()
    }

    /// Shows a scene for a few seconds; nil seconds keeps it on (debug flag).
    func showPreview(_ scene: AmbientScene, for seconds: Double? = 8) {
        previewTask?.cancel()
        withAnimation(.easeInOut(duration: 0.8)) { preview = scene }
        guard let seconds else { return }
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 1.2)) { self?.preview = nil }
        }
    }

    // MARK: - Choosing

    private func update() {
        let next = chooseScene(at: Date())
        guard next != scene else { return }
        withAnimation(.easeInOut(duration: 2)) { scene = next }
    }

    private func chooseScene(at date: Date) -> AmbientScene? {
        guard isEnabled else { return nil }
        if showsHolidays {
            if let holiday = Holiday.near(date, excluding: hiddenHolidays) { return .holiday(holiday) }
            if let calendarHoliday, !isHidden(calendarHoliday) { return .calendarHoliday(calendarHoliday) }
        }
        return followsTimeOfDay ? .time(DayPhase(at: date)) : nil
    }

    /// A holiday turned off in Settings stays off when the user's calendar lists it too.
    private func isHidden(_ title: String) -> Bool {
        hiddenHolidays.contains { holiday in
            let name = holiday.name.replacingOccurrences(of: " (US)", with: "")
            return title.localizedCaseInsensitiveContains(name)
        }
    }

    // MARK: - Motion

    private func setDisplayAsleep(_ asleep: Bool) {
        isDisplayAsleep = asleep
        updateMotion()
        if !asleep { update() }
    }

    private func updateMotion() {
        isAnimated = !isDisplayAsleep
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
