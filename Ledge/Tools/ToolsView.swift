import SwiftUI

/// "Timer & Clipboard" tab.
struct ToolsView: View {
    @ObservedObject var timer: TimerStore
    @ObservedObject var clipboard: ClipboardStore

    var body: some View {
        HStack(spacing: 18) {
            TimerPanel(timer: timer)
                .frame(width: 250)
            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(width: 1, height: 100)
            ClipboardPanel(clipboard: clipboard)
                .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Timer

private struct TimerPanel: View {
    @ObservedObject var timer: TimerStore

    var body: some View {
        HStack(spacing: 16) {
            TimelineView(.periodic(from: .now, by: 0.25)) { context in
                let remaining = timer.remaining(at: context.date)
                let fraction = timer.duration > 0 ? remaining / timer.duration : 0
                ZStack {
                    Circle().stroke(.white.opacity(0.12), lineWidth: 5)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(format(remaining))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(timer.state == .idle ? Color.notchSecondary : .white)
                }
                .frame(width: 84, height: 84)
            }

            VStack(alignment: .leading, spacing: 6) {
                switch timer.state {
                case .idle:
                    Text("Start a timer")
                        .font(.caption)
                        .foregroundStyle(Color.notchSecondary)
                    LazyVGrid(columns: [GridItem(.fixed(62)), GridItem(.fixed(62))], spacing: 6) {
                        ForEach([1, 5, 10, 25], id: \.self) { minutes in
                            Button("\(minutes) min") { timer.start(minutes: minutes) }
                        }
                    }
                case .running, .paused:
                    if case .paused = timer.state {
                        Button { timer.resume() } label: { Label("Resume", systemImage: "play.fill") }
                    } else {
                        Button { timer.pause() } label: { Label("Pause", systemImage: "pause.fill") }
                    }
                    Button { timer.add(minutes: 1) } label: { Label("1 min", systemImage: "plus") }
                    Button { timer.reset() } label: { Label("Reset", systemImage: "xmark") }
                }
            }
            .buttonStyle(PillButtonStyle())
        }
    }

    private func format(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded(.up))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - Clipboard

private struct ClipboardPanel: View {
    @ObservedObject var clipboard: ClipboardStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Clipboard")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.notchSecondary)
                Spacer()
                if !clipboard.items.isEmpty {
                    Button("Clear") { withAnimation { clipboard.clear() } }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.notchSecondary)
                }
            }

            if clipboard.items.isEmpty {
                Text("Text you copy shows up here. Click an item to copy it again.")
                    .font(.caption)
                    .foregroundStyle(Color.notchSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .multilineTextAlignment(.center)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(clipboard.items, id: \.self) { item in
                            ClipboardRow(text: item) {
                                clipboard.copy(item)
                            } onRemove: {
                                withAnimation { clipboard.remove(item) }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct ClipboardRow: View {
    let text: String
    let onCopy: () -> Void
    let onRemove: () -> Void
    @State private var justCopied = false
    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            Text(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "))
                .font(.system(size: 11.5))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: justCopied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(justCopied ? .green : Color.notchSecondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(isHovering ? 0.14 : 0.07)))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture {
            onCopy()
            justCopied = true
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                justCopied = false
            }
        }
        .contextMenu {
            Button("Copy", action: onCopy)
            Button("Remove", role: .destructive, action: onRemove)
        }
        .help(text)
    }
}
