import AppKit
import SwiftUI

/// A short-lived alert shown while the notch is closed: it widens to show an icon on the
/// left of the camera housing and a value on the right, then shrinks back.
enum NotchActivity: Equatable {
    case charging(level: Int)
    case onBattery(level: Int)
    case lowBattery(level: Int)
    case nowPlaying(title: String, artist: String, artwork: NSImage?)
    case timerFinished
    case speedTestDone(downloadMbps: Double)

    /// A line shown under the camera housing, for alerts that need words.
    var message: String? {
        if case .lowBattery = self { return "Connect to charger" }
        return nil
    }
}

struct ActivityLeadingView: View {
    let activity: NotchActivity

    var body: some View {
        switch activity {
        case .charging:
            Image(systemName: "bolt.fill").foregroundStyle(.green)
        case .onBattery:
            Image(systemName: "battery.75percent").foregroundStyle(.white)
        case .lowBattery(let level):
            Image(systemName: level <= 10 ? "battery.0percent" : "battery.25percent")
                .foregroundStyle(.red)
                .symbolEffect(.pulse)
        case .nowPlaying(_, _, let artwork):
            Group {
                if let artwork {
                    Image(nsImage: artwork).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.white.opacity(0.15))
                }
            }
            .frame(width: 22, height: 22)
            .clipShape(RoundedRectangle(cornerRadius: 5))
        case .timerFinished:
            Image(systemName: "timer").foregroundStyle(.orange)
        case .speedTestDone:
            Image(systemName: "speedometer").foregroundStyle(.cyan)
        }
    }
}

struct ActivityTrailingView: View {
    let activity: NotchActivity

    var body: some View {
        Group {
            switch activity {
            case .charging(let level):
                Text("\(level)%").foregroundStyle(.green)
            case .onBattery(let level):
                Text("\(level)%").foregroundStyle(.white)
            case .lowBattery(let level):
                Text("\(level)%").foregroundStyle(.red)
            case .nowPlaying:
                EqualizerBars()
            case .timerFinished:
                Text("Done").foregroundStyle(.orange)
            case .speedTestDone(let mbps):
                Text("↓\(formatSpeed(mbps))").foregroundStyle(.cyan)
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
    }
}

/// Small animated bars used to signal "music is playing".
struct EqualizerBars: View {
    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 3, height: 4 + 10 * abs(sin(time * 4 + Double(index) * 1.3)))
                }
            }
            .frame(height: 14)
        }
    }
}
