import SwiftUI

/// "Now Playing" tab: artwork, track info, progress and transport controls.
struct MediaView: View {
    @ObservedObject var media: MediaController

    var body: some View {
        if let track = media.nowPlaying {
            HStack(spacing: 18) {
                Artwork(image: media.artwork)
                    .frame(width: 112, height: 112)

                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                    Text(track.artist)
                        .font(.callout)
                        .foregroundStyle(Color.notchSecondary)
                        .lineLimit(1)

                    ProgressRow(track: track)
                        .padding(.top, 8)

                    HStack(spacing: 28) {
                        ControlButton(symbol: "backward.fill", size: 16, action: media.previousTrack)
                        ControlButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 22, action: media.playPause)
                        ControlButton(symbol: "forward.fill", size: 16, action: media.nextTrack)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(track.source.rawValue)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Color.notchSecondary)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        } else if media.isAccessDenied {
            EmptyMediaState(
                symbol: "lock.fill",
                message: "Allow Ledge to control your music app in System Settings › Privacy & Security › Automation."
            ) {
                Button("Open Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        } else {
            EmptyMediaState(symbol: "music.note", message: "Nothing playing") {
                ForEach(NowPlaying.Source.allCases.filter(MediaController.isInstalled), id: \.self) { source in
                    Button("Open \(source.rawValue)") { media.open(source) }
                }
            }
        }
    }
}

private struct Artwork: View {
    let image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.08))
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 34))
                    .foregroundStyle(Color.notchSecondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct ProgressRow: View {
    let track: NowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let position = track.position(at: context.date)
            let fraction = track.duration > 0 ? position / track.duration : 0

            HStack(spacing: 8) {
                Text(format(position))
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(.white).frame(width: proxy.size.width * fraction)
                    }
                }
                .frame(height: 4)
                Text(format(track.duration))
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Color.notchSecondary)
        }
    }

    private func format(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

private struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .frame(width: 36, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct EmptyMediaState<Actions: View>: View {
    let symbol: String
    let message: String
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(Color.notchSecondary)
            Text(message)
                .font(.callout)
                .foregroundStyle(Color.notchSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            HStack(spacing: 10) { actions }
                .buttonStyle(PillButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Small rounded button used throughout the panel.
struct PillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.25 : 0.14)))
            .foregroundStyle(.white)
    }
}
