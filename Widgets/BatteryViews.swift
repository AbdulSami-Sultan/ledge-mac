import SwiftUI

/// Compact "84% [battery]" shown in the header, to the right of the notch.
struct BatteryBadge: View {
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        if battery.hasBattery {
            HStack(spacing: 5) {
                Text("\(battery.level)%")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Image(systemName: battery.symbolName)
                    .font(.system(size: 14))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(battery.isCharging ? .green : .white, .white.opacity(0.5))
            }
            .foregroundStyle(.white.opacity(0.85))
        }
    }
}

/// Larger ring gauge used on the Home tab.
struct BatteryRing: View {
    @ObservedObject var battery: BatteryMonitor

    private var tint: Color {
        if battery.isCharging { return .green }
        if battery.level <= 20 { return .red }
        return .white
    }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.12), lineWidth: 6)
                Circle()
                    .trim(from: 0, to: battery.hasBattery ? CGFloat(battery.level) / 100 : 1)
                    .stroke(tint, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut, value: battery.level)
                if battery.hasBattery {
                    Text("\(battery.level)%")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                } else {
                    Image(systemName: "powerplug.fill")
                }
            }
            .frame(width: 62, height: 62)

            Text(statusText)
                .font(.caption2)
                .foregroundStyle(Color.notchSecondary)
        }
    }

    private var statusText: String {
        guard battery.hasBattery else { return "Power adapter" }
        if battery.isCharging { return "Charging" }
        if battery.isPluggedIn { return "Plugged in" }
        return "On battery"
    }
}
