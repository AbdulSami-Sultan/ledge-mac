import SwiftUI
import UniformTypeIdentifiers

/// "Convert" tab: drop images on the left, pick format / quality / size on the right.
struct ConvertView: View {
    @ObservedObject var converter: ConverterStore

    var body: some View {
        HStack(spacing: 16) {
            ResultsPanel(converter: converter)
                .frame(maxWidth: .infinity)
            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(width: 1, height: 110)
            SettingsPanel(converter: converter)
                .frame(width: 300)
        }
    }
}

// MARK: - Results / drop zone

private struct ResultsPanel: View {
    @ObservedObject var converter: ConverterStore
    @State private var isTargeted = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(isTargeted ? Color.accentColor.opacity(0.15) : .white.opacity(0.04))
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(
                    isTargeted ? Color.accentColor : .white.opacity(converter.jobs.isEmpty ? 0.18 : 0),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )

            if converter.jobs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo.badge.arrow.down")
                        .font(.title2)
                    Text("Drop images to convert")
                        .font(.callout)
                    Button("Choose…") { converter.chooseImages() }
                        .buttonStyle(PillButtonStyle())
                }
                .foregroundStyle(Color.notchSecondary)
            } else {
                VStack(spacing: 6) {
                    HStack {
                        Text(converter.isWorking ? "Converting…" : summary)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.notchSecondary)
                        Spacer()
                        if !converter.finishedOutputs.isEmpty {
                            Button("Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting(converter.finishedOutputs)
                            }
                        }
                        Button("Clear") { withAnimation { converter.clear() } }
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.weight(.medium))

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(converter.jobs) { job in
                                JobRow(job: job)
                            }
                        }
                    }
                }
                .padding(8)
            }
        }
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            NSItemProvider.loadFileURLs(from: providers) { converter.convert($0) }
            return true
        }
    }

    private var summary: String {
        let outputs = converter.jobs.compactMap { job -> ConversionOutput? in
            if case .done(let output) = job.state { return output }
            return nil
        }
        let before = outputs.reduce(0) { $0 + $1.originalBytes }
        let after = outputs.reduce(0) { $0 + $1.outputBytes }
        let count = outputs.count == 1 ? "1 image" : "\(outputs.count) images"
        guard before > 0 else { return count }
        return "\(count) · \(formatBytes(before)) → \(formatBytes(after))"
    }
}

private struct JobRow: View {
    let job: ConverterStore.Job

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: outputURL?.path ?? job.source.path))
                .resizable()
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(outputURL?.lastPathComponent ?? job.source.lastPathComponent)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                detail
                    .font(.system(size: 10))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if case .working = job.state {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 8).fill(.white.opacity(0.07)))
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            if let outputURL { NSWorkspace.shared.open(outputURL) }
        }
        .onDrag {
            NSItemProvider(contentsOf: outputURL ?? job.source) ?? NSItemProvider()
        }
        .contextMenu {
            if let outputURL {
                Button("Open") { NSWorkspace.shared.open(outputURL) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([outputURL]) }
            }
        }
    }

    private var outputURL: URL? {
        if case .done(let output) = job.state { return output.url }
        return nil
    }

    @ViewBuilder
    private var detail: some View {
        switch job.state {
        case .working:
            Text("Converting…").foregroundStyle(Color.notchSecondary)
        case .failed(let message):
            Text(message).foregroundStyle(.red)
        case .done(let output):
            let change = Int((output.sizeChange * 100).rounded())
            HStack(spacing: 4) {
                Text("\(formatBytes(output.originalBytes)) → \(formatBytes(output.outputBytes))")
                    .foregroundStyle(Color.notchSecondary)
                Text(change <= 0 ? "−\(abs(change))%" : "+\(change)%")
                    .foregroundStyle(change <= 0 ? .green : .orange)
                    .fontWeight(.semibold)
                Text("· \(output.pixelWidth)×\(output.pixelHeight)")
                    .foregroundStyle(Color.notchSecondary)
            }
        }
    }
}

// MARK: - Settings

private struct SettingsPanel: View {
    @ObservedObject var converter: ConverterStore

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            row("Format") {
                ChipPicker(options: ImageFormat.writable, selection: $converter.format, label: \.label)
            }
            row("Quality") {
                if converter.format.supportsQuality {
                    HStack(spacing: 8) {
                        Slider(value: $converter.quality, in: 0.1...1, step: 0.05)
                            .controlSize(.mini)
                            .tint(.white)
                        Text("\(Int((converter.quality * 100).rounded()))%")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(width: 32, alignment: .trailing)
                    }
                } else {
                    Text("Lossless")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.notchSecondary)
                }
            }
            row("Max size") {
                ChipPicker(options: MaxImageSize.allCases, selection: $converter.maxSize, label: \.label)
            }
            row("Metadata") {
                HStack {
                    Toggle(converter.keepMetadata ? "Keep" : "Remove", isOn: $converter.keepMetadata)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.system(size: 10.5, weight: .medium))
                    Spacer()
                    if converter.canConvertAgain {
                        Button("Convert again") { converter.convertAgain() }
                            .buttonStyle(PillButtonStyle())
                            .transition(.opacity)
                    }
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: converter.canConvertAgain)
        .frame(maxHeight: .infinity)
    }

    private func row<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.notchSecondary)
                .frame(width: 54, alignment: .leading)
            content()
        }
        .frame(height: 22)
    }
}

/// Compact capsule segmented control. (Pop-up menus are avoided in the panel: moving the
/// pointer onto a menu could leave the notch's hover area and close it.)
struct ChipPicker<Value: Hashable>: View {
    let options: [Value]
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button { selection = option } label: {
                    Text(label(option))
                        .font(.system(size: 10.5, weight: .semibold))
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(Capsule().fill(isSelected ? .white.opacity(0.92) : .white.opacity(0.1)))
                        .foregroundStyle(isSelected ? .black : .white.opacity(0.8))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

func formatBytes(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

extension NSItemProvider {
    /// Loads the file URLs from dropped items and hands them over together, on the main actor.
    static func loadFileURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
        Task { @MainActor in
            var urls: [URL] = []
            for provider in providers {
                let url: URL? = await withCheckedContinuation { continuation in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        continuation.resume(returning: url)
                    }
                }
                if let url { urls.append(url) }
            }
            completion(urls)
        }
    }
}
