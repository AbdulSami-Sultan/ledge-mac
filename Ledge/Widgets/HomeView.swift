import SwiftUI

/// Default tab: clock, this week at a glance, battery.
struct HomeView: View {
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        HStack(spacing: 20) {
            ClockWidget()
            divider
            WeekStrip()
            divider
            BatteryRing(battery: battery)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var divider: some View {
        Rectangle()
            .fill(.white.opacity(0.12))
            .frame(width: 1, height: 70)
    }
}

struct ClockWidget: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 2) {
                Text(context.date, format: .dateTime.hour().minute())
                    .font(.system(size: 36, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(context.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.callout)
                    .foregroundStyle(Color.notchSecondary)
            }
            .fixedSize()
        }
    }
}

struct WeekStrip: View {
    var body: some View {
        TimelineView(.everyMinute) { context in
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: context.date)
            let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today

            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { offset in
                    let day = calendar.date(byAdding: .day, value: offset, to: weekStart) ?? today
                    let isToday = calendar.isDate(day, inSameDayAs: today)

                    VStack(spacing: 5) {
                        Text(day, format: .dateTime.weekday(.narrow))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.notchSecondary)
                        Text(day, format: .dateTime.day())
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(isToday ? Color.accentColor : .clear))
                            .foregroundStyle(isToday ? .white : .white.opacity(0.8))
                    }
                }
            }
        }
    }
}
