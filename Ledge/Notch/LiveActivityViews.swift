import SwiftUI

/// Left of the camera housing while music plays or a timer runs.
struct LiveLeadingView: View {
    let live: NotchViewModel.LiveActivity
    @ObservedObject var media: MediaController
    @ObservedObject var timer: TimerStore
    @ObservedObject var speed: SpeedTestStore

    var body: some View {
        switch live {
        case .music:
            SpinningArtwork(image: media.artwork, isPlaying: media.nowPlaying?.isPlaying == true)
        case .timer:
            MiniTimerRing(timer: timer)
        case .speedTest:
            MiniSpeedGauge(speed: speed)
        }
    }
}

/// Right of the camera housing while music plays or a timer runs.
struct LiveTrailingView: View {
    let live: NotchViewModel.LiveActivity
    @ObservedObject var timer: TimerStore
    @ObservedObject var speed: SpeedTestStore

    var body: some View {
        switch live {
        case .speedTest:
            LiveSpeedValue(speed: speed)
        case .music:
            EqualizerBars()
        case .timer:
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                Text(countdown(timer.remaining(at: context.date)))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.orange)
                    .opacity(isPaused ? 0.5 : 1)
            }
        }
    }

    private var isPaused: Bool {
        if case .paused = timer.state { return true }
        return false
    }

    private func countdown(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return total >= 3600
            ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
            : String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Album art clipped to a disc that turns slowly while playing, like a record.
private struct SpinningArtwork: View {
    let image: NSImage?
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(paused: !isPlaying)) { context in
            let seconds = context.date.timeIntervalSinceReferenceDate
            let angle = seconds.truncatingRemainder(dividingBy: 8) / 8 * 360

            ZStack {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "music.note")
                        .font(.system(size: 10, weight: .bold))
                }
                Circle().fill(.black).frame(width: 5, height: 5) // spindle hole
            }
            .frame(width: 22, height: 22)
            .clipShape(Circle())
            .overlay(Circle().stroke(.white.opacity(0.15), lineWidth: 0.5))
            .rotationEffect(.degrees(angle))
        }
    }
}

private struct MiniTimerRing: View {
    @ObservedObject var timer: TimerStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let fraction = timer.duration > 0 ? timer.remaining(at: context.date) / timer.duration : 0
            ZStack {
                Circle().stroke(.orange.opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(.orange, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: fraction)
            }
            .frame(width: 16, height: 16)
        }
    }
}

/// A soft green line that breathes just below the closed notch while charging.
/// It sits outside the notch shape on purpose: anything drawn inside the camera
/// housing's outline is hidden by the hardware.
struct ChargingGlow: View {
    let width: CGFloat

    var body: some View {
        TimelineView(.animation) { context in
            let seconds = context.date.timeIntervalSinceReferenceDate
            let pulse = (sin(seconds * 2.2) + 1) / 2 // 0...1, about a 3 second cycle

            Capsule()
                .fill(Color.green)
                .frame(width: width * (0.45 + 0.15 * pulse), height: 2.5)
                .shadow(color: .green.opacity(0.9), radius: 3 + 4 * pulse)
                .shadow(color: .green.opacity(0.5 * pulse), radius: 10)
                .opacity(0.45 + 0.55 * pulse)
        }
        .allowsHitTesting(false)
    }
}

/// Tiny gauge for the closed notch: phase-coloured arc filling with the phase's progress,
/// with a spinning tip so it always looks alive.
private struct MiniSpeedGauge: View {
    @ObservedObject var speed: SpeedTestStore

    var body: some View {
        TimelineView(.animation) { context in
            let spin = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.15), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(0.04, speed.phaseProgress))
                    .stroke(speed.phase.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.2), value: speed.phaseProgress)
                Circle()
                    .fill(speed.phase.tint)
                    .frame(width: 3, height: 3)
                    .offset(y: -6)
                    .rotationEffect(.degrees(spin))
                Image(systemName: "speedometer")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
            }
            .frame(width: 20, height: 20)
        }
    }
}

/// Current speed (or ping) right of the camera housing while a test runs.
private struct LiveSpeedValue: View {
    @ObservedObject var speed: SpeedTestStore

    var body: some View {
        HStack(spacing: 2) {
            switch speed.phase {
            case .download, .upload:
                Image(systemName: speed.phase == .download ? "arrow.down" : "arrow.up")
                    .font(.system(size: 9, weight: .bold))
                Text(formatSpeed(speed.liveValue))
                    .contentTransition(.numericText(value: speed.liveValue))
            case .ping:
                Text(speed.liveValue > 0 ? String(format: "%.0fms", speed.liveValue) : "ping")
            default:
                Text("…")
            }
        }
        .font(.system(size: 12, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(speed.phase.tint)
        .animation(.snappy(duration: 0.2), value: speed.liveValue)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}
