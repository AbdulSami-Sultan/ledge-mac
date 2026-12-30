import EventKit
import SwiftUI

/// Upcoming events from the user's calendars (today and tomorrow).
@MainActor
final class CalendarStore: ObservableObject {
    enum Access {
        case notDetermined
        case granted
        case denied
    }

    @Published private(set) var access: Access
    @Published private(set) var events: [EKEvent] = []
    /// Name of a holiday today or in the next two days, from a holiday calendar the user has.
    @Published private(set) var holiday: String?

    private let store = EKEventStore()
    private var timer: Timer?

    init() {
        access = Self.currentAccess()
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        // Also drop events as they end.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        reload()
    }

    func requestAccess() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            Task { @MainActor in
                self?.access = granted ? .granted : .denied
                self?.reload()
            }
        }
    }

    func reload() {
        if DemoMode.isOn {
            access = .granted
            events = DemoData.events(in: store)
            return
        }
        access = Self.currentAccess()
        guard access == .granted else {
            events = []
            holiday = nil
            return
        }
        let now = Date()
        let calendar = Calendar.current
        guard let end = calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: now)) else { return }

        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(4)
            .map { $0 }
        holiday = nextHoliday(from: calendar.startOfDay(for: now))
    }

    private func nextHoliday(from today: Date) -> String? {
        let calendars = store.calendars(for: .event).filter { Self.isHolidayCalendar($0.title) }
        guard !calendars.isEmpty, let end = Calendar.current.date(byAdding: .day, value: 3, to: today) else { return nil }
        let predicate = store.predicateForEvents(withStart: today, end: end, calendars: calendars)
        return store.events(matching: predicate)
            .filter(\.isAllDay)
            .min { $0.startDate < $1.startDate }?
            .title
    }

    /// Apple's and Google's holiday calendars are only recognizable by name ("US Holidays",
    /// "Holidays in Pakistan"), so match the word in a few languages.
    private static func isHolidayCalendar(_ title: String) -> Bool {
        ["holiday", "feiertag", "festivo", "férié", "festività", "feriado", "feestdag", "helligdag", "helgdag", "święta", "tatil", "праздник"]
            .contains { title.localizedCaseInsensitiveContains($0) }
    }

    private static func currentAccess() -> Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }
}

extension EKEvent {
    var tint: Color {
        calendar.map { Color(nsColor: $0.color) } ?? .accentColor
    }

    func isHappening(at date: Date) -> Bool {
        startDate <= date && date < endDate
    }
}
