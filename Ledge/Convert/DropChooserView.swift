import SwiftUI

/// Shown when images are dragged onto the closed notch: drop on the left to park them on the
/// Shelf, on the right to convert them.
struct DropChooserView: View {
    @ObservedObject var model: NotchViewModel

    var body: some View {
        HStack(spacing: 12) {
            DropTarget(symbol: "tray.and.arrow.down.fill", title: "Shelf", subtitle: "Keep for later") { urls in
                model.shelf.add(urls)
                model.finishDropChoice(showing: .shelf)
            }
            DropTarget(symbol: "photo.badge.arrow.down", title: "Convert", subtitle: "Compress or change format") { urls in
                model.converter.convert(urls)
                model.finishDropChoice(showing: .convert)
            }
        }
    }
}

private struct DropTarget: View {
    let symbol: String
    let title: String
    let subtitle: String
    let onDrop: @MainActor ([URL]) -> Void
    @State private var isTargeted = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 24))
                .symbolEffect(.bounce, value: isTargeted)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(Color.notchSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16)
                .fill(isTargeted ? Color.accentColor.opacity(0.22) : .white.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(
                    isTargeted ? Color.accentColor : .white.opacity(0.18),
                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                )
        )
        .scaleEffect(isTargeted ? 1.03 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isTargeted)
        .onDrop(of: [.fileURL], isTargeted: $isTargeted) { providers in
            NSItemProvider.loadFileURLs(from: providers, completion: onDrop)
            return true
        }
    }
}
