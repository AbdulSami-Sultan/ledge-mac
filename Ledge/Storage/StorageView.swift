import SwiftUI
import UniformTypeIdentifiers

/// "Storage" tab: disk overview and history on the left, cleanup suggestions on the right.
struct StorageView: View {
    @ObservedObject var storage: StorageStore

    var body: some View {
        HStack(spacing: 16) {
            DiskCard(storage: storage)
                .frame(width: 220)
            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(width: 1, height: 110)
            SuggestionsPanel(storage: storage)
                .frame(maxWidth: .infinity)
        }
        .onAppear { storage.scanIfStale() }
    }
}

// MARK: - Disk card

private struct DiskCard: View {
    @ObservedObject var storage: StorageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let disk = storage.overview {
                Text(disk.name)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.notchSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(formatBytes(disk.availableBytes))
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                    Text("free of \(formatBytes(disk.totalBytes))")
                        .font(.caption)
                        .foregroundStyle(Color.notchSecondary)
                }
                UsageBar(disk: disk, reclaimable: storage.reclaimableBytes)
                    .frame(height: 8)
                HStack(spacing: 10) {
                    legend(color: .white.opacity(0.85), text: "Used \(formatBytes(disk.usedBytes))")
                    if storage.reclaimableBytes > 0 {
                        legend(color: .orange, text: "Cleanable \(formatBytes(storage.reclaimableBytes))")
                    }
                }
                HistoryRow(storage: storage)
                    .padding(.top, 2)
            } else {
                Text("Couldn't read disk information")
                    .font(.caption)
                    .foregroundStyle(Color.notchSecondary)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func legend(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.notchSecondary)
                .lineLimit(1)
        }
    }
}

/// Used space (white) with the cleanable part highlighted (orange), then free space.
private struct UsageBar: View {
    let disk: DiskOverview
    let reclaimable: Int64

    var body: some View {
        GeometryReader { proxy in
            let total = max(Double(disk.totalBytes), 1)
            let usedWidth = proxy.size.width * Double(disk.usedBytes) / total
            let cleanableWidth = min(usedWidth, proxy.size.width * Double(reclaimable) / total)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.12))
                HStack(spacing: 0) {
                    Rectangle().fill(.white.opacity(0.85)).frame(width: max(0, usedWidth - cleanableWidth))
                    Rectangle().fill(Color.orange).frame(width: cleanableWidth)
                }
                .clipShape(Capsule())
            }
        }
    }
}

/// Sparkline of free space per day, plus the change over the past week.
private struct HistoryRow: View {
    @ObservedObject var storage: StorageStore

    var body: some View {
        HStack(spacing: 8) {
            Sparkline(values: storage.history.suffix(14).map { Double($0.availableBytes) })
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(width: 70, height: 20)
            Text(changeText)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.notchSecondary)
                .lineLimit(2)
        }
    }

    private var changeText: String {
        guard let change = storage.weeklyChange else {
            return storage.history.count < 2 ? "Free space history builds up day by day" : "Free space, last \(storage.history.count) days"
        }
        if abs(change) < 100_000_000 { return "About the same as a week ago" }
        return change < 0
            ? "\(formatBytes(-change)) less free than a week ago"
            : "\(formatBytes(change)) more free than a week ago"
    }
}

private struct Sparkline: Shape {
    let values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, let low = values.min(), let high = values.max() else {
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            return path
        }
        let range = max(high - low, 1)
        for (index, value) in values.enumerated() {
            let point = CGPoint(
                x: rect.minX + rect.width * Double(index) / Double(values.count - 1),
                y: rect.maxY - rect.height * (value - low) / range
            )
            index == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        return path
    }
}

// MARK: - Suggestions

private struct SuggestionsPanel: View {
    @ObservedObject var storage: StorageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("Suggestions")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.notchSecondary)
                if let message = storage.message {
                    Text(message)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.green)
                        .lineLimit(1)
                }
                Spacer()
                if storage.isScanning {
                    ProgressView().controlSize(.mini)
                    Text("Scanning…")
                        .font(.caption2)
                        .foregroundStyle(Color.notchSecondary)
                } else {
                    Button { storage.scan() } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.notchSecondary)
                        .help("Scan again")
                }
            }

            if storage.suggestions.isEmpty && storage.largeFiles.isEmpty {
                Text(storage.isScanning ? "Looking for space you can free up…" : "Nothing to clean up right now")
                    .font(.caption)
                    .foregroundStyle(Color.notchSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 4) {
                        ForEach(storage.suggestions) { suggestion in
                            SuggestionRow(suggestion: suggestion, storage: storage)
                        }
                        if !storage.largeFiles.isEmpty {
                            Text("Large files")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.notchSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                            ForEach(storage.largeFiles) { file in
                                LargeFileRow(file: file) { storage.reveal(file.url) }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

private struct SuggestionRow: View {
    let suggestion: CleanupSuggestion
    @ObservedObject var storage: StorageStore

    private var isConfirming: Bool { storage.confirming == suggestion.id }
    private var isCleaning: Bool { storage.cleaning.contains(suggestion.id) }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: suggestion.symbol)
                .font(.system(size: 12))
                .frame(width: 18)
                .foregroundStyle(suggestion.isCleanable ? .orange : Color.notchSecondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(suggestion.title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(isConfirming ? confirmText : suggestion.detail)
                    .font(.system(size: 10))
                    .foregroundStyle(isConfirming ? .orange : Color.notchSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let bytes = suggestion.bytes {
                Text(formatBytes(bytes))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }

            actions
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(isConfirming ? 0.12 : 0.07)))
        .animation(.easeOut(duration: 0.15), value: isConfirming)
    }

    @ViewBuilder
    private var actions: some View {
        if isCleaning {
            ProgressView().controlSize(.mini).frame(width: 46)
        } else if isConfirming {
            HStack(spacing: 4) {
                Button("Cancel") { storage.confirming = nil }
                    .buttonStyle(SmallButtonStyle(tint: .white.opacity(0.14)))
                Button(suggestion.confirmVerb) { storage.clean(suggestion) }
                    .buttonStyle(SmallButtonStyle(tint: .red.opacity(0.8)))
            }
        } else {
            HStack(spacing: 4) {
                Button { storage.reveal(suggestion.location) } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(SmallButtonStyle(tint: .white.opacity(0.1)))
                    .help("Show in Finder")
                if case .emptyTrash = suggestion.action, suggestion.bytes == nil {
                    Button("Allow") { storage.openFullDiskAccessSettings() }
                        .buttonStyle(SmallButtonStyle(tint: .white.opacity(0.14)))
                        .help("Give Ledge Full Disk Access to measure the Trash")
                }
                if suggestion.isCleanable {
                    Button("Clean") { storage.requestClean(suggestion) }
                        .buttonStyle(SmallButtonStyle(tint: .white.opacity(0.18)))
                }
            }
        }
    }

    private var confirmText: String {
        let size = suggestion.bytes.map { formatBytes($0) + " " } ?? ""
        switch suggestion.action {
        case .moveToTrash: return "Move \(size)to the Trash?"
        case .emptyTrash: return "Permanently delete everything in the Trash?"
        default: return "Permanently delete \(size)? This can't be undone."
        }
    }
}

private struct LargeFileRow: View {
    let file: LargeFile
    let onReveal: () -> Void

    private var fileIcon: NSImage {
        if FileManager.default.fileExists(atPath: file.url.path) {
            return NSWorkspace.shared.icon(forFile: file.url.path)
        }
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: file.url.pathExtension) ?? .data)
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: fileIcon)
                .resizable()
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(file.url.lastPathComponent)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(file.url.deletingLastPathComponent().path.replacingOccurrences(of: StorageScanner.home.path, with: "~"))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.notchSecondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(formatBytes(file.bytes))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Button(action: onReveal) { Image(systemName: "magnifyingglass") }
                .buttonStyle(SmallButtonStyle(tint: .white.opacity(0.1)))
                .help("Show in Finder")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.07)))
    }
}

private struct SmallButtonStyle: ButtonStyle {
    let tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill(tint.opacity(configuration.isPressed ? 0.6 : 1)))
            .foregroundStyle(.white)
    }
}
