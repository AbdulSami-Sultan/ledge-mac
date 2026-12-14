import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Drop files onto the notch to park them; drag them back out wherever you need them.
struct ShelfView: View {
    @ObservedObject var store: ShelfStore
    @State private var isTargeted = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(isTargeted ? Color.accentColor.opacity(0.15) : .white.opacity(0.04))
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    isTargeted ? Color.accentColor : .white.opacity(0.18),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )

            if store.items.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "tray.and.arrow.down.fill")
                        .font(.title2)
                    Text("Drop files here to keep them handy")
                        .font(.callout)
                }
                .foregroundStyle(Color.notchSecondary)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(store.items, id: \.self) { url in
                            ShelfItemView(url: url) { store.remove(url) }
                        }
                    }
                    .padding(10)
                }
                .overlay(alignment: .topTrailing) {
                    Button("Clear") { withAnimation { store.clear() } }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color.notchSecondary)
                        .padding(8)
                }
            }
        }
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        withAnimation(.snappy) { store.add([url]) }
                    }
                }
            }
            return true
        }
    }
}

private struct ShelfItemView: View {
    let url: URL
    let onRemove: () -> Void
    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 44, height: 44)
            Text(url.lastPathComponent)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 72)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(isHovering ? 0.12 : 0)))
        .overlay(alignment: .topTrailing) {
            if isHovering {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .gray)
                }
                .buttonStyle(.plain)
                .offset(x: 2, y: -2)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(url) }
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .contextMenu {
            Button("Open") { NSWorkspace.shared.open(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Remove from Shelf", role: .destructive, action: onRemove)
        }
        .help(url.path)
    }
}
