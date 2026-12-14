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
