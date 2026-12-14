import AppKit
import SwiftUI

/// A red glow that pulses around the edge of the screen as a low-battery warning.
/// Lives in its own full-screen, click-through window above everything else.
@MainActor
final class BezelGlowController {
    private final class State: ObservableObject {
        @Published var isVisible = false
        @Published var isCritical = false
    }

    private let state = State()
    private var window: NSPanel?
    private var hideTask: Task<Void, Never>?

    /// Pulses for `duration` seconds, then fades out.
    func flash(critical: Bool, duration: TimeInterval = 6) {
        guard let screen = NSScreen.notchScreen else { return }
        let window = window ?? makeWindow()
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()

        state.isCritical = critical
        withAnimation(.easeOut(duration: 0.35)) { state.isVisible = true }

        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        guard state.isVisible else { return }
        withAnimation(.easeIn(duration: 0.5)) { state.isVisible = false }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.6))
            guard let self, !self.state.isVisible else { return }
            self.window?.orderOut(nil)
        }
    }

    private func makeWindow() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true // never blocks clicks
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        // Just below the notch panel, above apps and the menu bar.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let hosting = NSHostingView(rootView: BezelGlowView(state: state))
        hosting.sizingOptions = []
        panel.contentView = hosting
        window = panel
        return panel
    }

    private struct BezelGlowView: View {
        @ObservedObject var state: State

        var body: some View {
            TimelineView(.animation(paused: !state.isVisible)) { context in
                let seconds = context.date.timeIntervalSinceReferenceDate
                // Critical: faster and stronger.
                let speed = state.isCritical ? 5.5 : 3.0
                let pulse = (sin(seconds * speed) + 1) / 2
                let strength = state.isCritical ? 1.0 : 0.65
                let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

                ZStack {
                    shape
                        .strokeBorder(Color.red.opacity(0.55 * strength), lineWidth: 60)
                        .blur(radius: 50)
                        .opacity(0.3 + 0.7 * pulse)
                    shape
                        .strokeBorder(Color.red.opacity(0.8 * strength), lineWidth: 16)
                        .blur(radius: 14)
                        .opacity(0.4 + 0.6 * pulse)
                    shape
                        .strokeBorder(Color(red: 1, green: 0.25, blue: 0.2), lineWidth: 3)
                        .opacity((0.5 + 0.5 * pulse) * strength)
                }
            }
            .opacity(state.isVisible ? 1 : 0)
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}
