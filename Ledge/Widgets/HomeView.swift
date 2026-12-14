import EventKit
import SwiftUI

/// Default tab: clock with next-event countdown, upcoming events, this week.
struct HomeView: View {
    @ObservedObject var calendar: CalendarStore

    var body: some View {
        HStack(spacing: 18) {
            ClockWidget(nextEvent: calendar.events.first)
            divider
            EventsList(calendar: calendar)
                .frame(maxWidth: .infinity)
            divider
            WeekStrip()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.12))
            .frame(width: 1, height: 80)
    }
}

struct ClockWidget: View {
    let nextEvent: EKEvent?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.callout)
                    .foregroundStyle(Color.notchSecondary)
                if let countdown = countdown(at: context.date) {
                    Label(countdown, systemImage: "clock")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(nextEvent?.tint ?? .accentColor)
                        .lineLimit(1)
                        .padding(.top, 6)
                }
            }
            .frame(width: 160, alignment: .leading)
        }
    }

    /// "Standup in 12 min", "Standup now", or nil when nothing is coming up in the next 12 hours.
    private func countdown(at now: Date) -> String? {
        guard let event = nextEvent else { return nil }
        let title = event.title ?? "Event"
        if event.isHappening(at: now) { return "\(title) now" }

        let minutes = Int((event.startDate.timeIntervalSince(now) / 60).rounded(.up))
        switch minutes {
        case ..<60: return "\(title) in \(minutes) min"
        case ..<(12 * 60): return "\(title) in \(minutes / 60) h \(minutes % 60) min"
        default: return nil
        }
    }
}

struct EventsList: View {
    @ObservedObject var calendar: CalendarStore

    var body: some View {
        switch calendar.access {
        case .notDetermined:
            prompt(symbol: "calendar", text: "See your next events here") {
                Button("Connect Calendar") { calendar.requestAccess() }
            }
        case .denied:
            prompt(symbol: "calendar.badge.exclamationmark", text: "Calendar access is off") {
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        case .granted:
            if calendar.events.isEmpty {
                prompt(symbol: "checkmark.circle", text: "No more events today or tomorrow") { EmptyView() }
            } else {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 7) {
                        ForEach(calendar.events.prefix(3), id: \.calendarItemIdentifier) { event in
                            EventRow(event: event, now: context.date)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func prompt<Actions: View>(symbol: String, text: String, @ViewBuilder actions: () -> Actions) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.title3)
            Text(text)
                .font(.caption)
                .multilineTextAlignment(.center)
            actions()
                .buttonStyle(PillButtonStyle())
        }
        .foregroundStyle(Color.notchSecondary)
        .frame(maxWidth: .infinity)
    }
}

private struct EventRow: View {
    let event: EKEvent
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Capsule()
                .fill(event.tint)
                .frame(width: 3, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title ?? "Event")
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 10.5))
                    .foregroundStyle(event.isHappening(at: now) ? event.tint : Color.notchSecondary)
                    .lineLimit(1)
            }
        }
    }

    private var timeText: String {
        if event.isHappening(at: now) {
            return "Now · until \(event.endDate.formatted(date: .omitted, time: .shortened))"
        }
        let time = "\(event.startDate.formatted(date: .omitted, time: .shortened)) – \(event.endDate.formatted(date: .omitted, time: .shortened))"
        return Calendar.current.isDateInTomorrow(event.startDate) ? "Tomorrow \(time)" : time
    }
}

struct WeekStrip: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: context.date)
            let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today

            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = calendar.date(byAdding: .day, value: offset, to: weekStart) ?? today
                    let isToday = calendar.isDate(day, inSameDayAs: today)

                    VStack(spacing: 5) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.notchSecondary)
                        Text(day, format: .dateTime.day())
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .frame(width: 25, height: 25)
                            .background(Circle().fill(isToday ? Color.accentColor : .clear))
                            .foregroundStyle(isToday ? .white : .white.opacity(0.8))
                    }
                }
            }
            .fixedSize()
        }
    }
}
