import AppKit
import SwiftUI

/// Owns the notch panel and decides when it opens and closes, based on where the pointer is.
@MainActor
final class NotchWindowController {
    let model = NotchViewModel()

    private let panel = NotchPanel()
    private var screen: NSScreen?
    private var eventMonitors: [Any] = []
    private var collapseTask: Task<Void, Never>?
    /// Drag-pasteboard change count at the last mouse-down. If it changes during a drag,
    /// a real drag-and-drop session (e.g. files from Finder) is in progress.
    private var dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount

    /// Extra room around the panel so the drop shadow isn't clipped by the window.
    private let windowPadding: CGFloat = 40

    init() {
        let hostingView = NSHostingView(rootView: NotchContentView(model: model))
        hostingView.sizingOptions = []
        panel.contentView = hostingView
        reposition()
        installEventMonitors()

        // Development flags: -NotchStartTab media|tools|shelf, -NotchStartExpanded YES
        if let tab = UserDefaults.standard.string(forKey: "NotchStartTab").flatMap(NotchViewModel.Tab.init) {
            model.tab = tab
        }
        #if DEBUG
        // -NotchDemoAlert charging|battery|low|music|timer previews a closed-notch alert.
        if let demo = UserDefaults.standard.string(forKey: "NotchDemoAlert") {
            let level = model.battery.level
            let activity: NotchActivity? = switch demo {
            case "charging": .charging(level: level)
            case "battery": .onBattery(level: level)
            case "low": .lowBattery(level: 9)
            case "music": .nowPlaying(title: "Demo", artist: "Ledge", artwork: nil)
            case "timer": .timerFinished
            default: nil
            }
            if let activity {
                Task { @MainActor [model] in
                    try? await Task.sleep(for: .seconds(1))
                    model.showActivity(activity, for: 8)
                }
            }
        }
        #endif
        if UserDefaults.standard.bool(forKey: "NotchStartExpanded") {
            expand(haptic: false)
        }
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func reposition() {
        guard let screen = NSScreen.notchScreen else { return }
        self.screen = screen
        model.notchSize = screen.notchSize

        let size = CGSize(
            width: model.expandedSize.width + windowPadding * 2,
            height: model.expandedSize.height + windowPadding
        )
        let origin = CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    // MARK: - Pointer tracking

    private func installEventMonitors() {
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .leftMouseDown]

        // Global: events headed to other apps (the panel ignores the mouse while collapsed).
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }) {
            eventMonitors.append(monitor)
        }

        // Local: events delivered to our own panel while it is open.
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
            return event
        }) {
            eventMonitors.append(monitor)
        }
    }

    private func handle(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
            return
        }
        guard let screen else { return }

        let pointer = NSEvent.mouseLocation
        if hotZone(on: screen).contains(pointer) {
            collapseTask?.cancel()
            collapseTask = nil
            guard !model.isExpanded else { return }

            if event.type == .leftMouseDragged {
                // Ignore window drags / text selections; only open for real drag-and-drop.
                let isDropSession = NSPasteboard(name: .drag).changeCount != dragChangeCountAtMouseDown
                guard isDropSession else { return }
                model.tab = .shelf
            }
            expand(haptic: true)
        } else if model.isExpanded, collapseTask == nil {
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                self?.collapse()
            }
        }
    }

    /// The area that keeps the notch open: the notch itself when closed, the full panel when open.
    private func hotZone(on screen: NSScreen) -> NSRect {
        let size = model.isExpanded
            ? model.expandedSize
            : CGSize(width: model.notchSize.width + 24, height: model.notchSize.height + 6)
        return NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height + 1 // include the very top pixel row
        )
    }

    // MARK: - State changes

    private func expand(haptic: Bool) {
        panel.ignoresMouseEvents = false
        model.dismissActivity()
        model.battery.refresh()
        model.calendar.reload()
        model.media.refresh()
        withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) {
            model.isExpanded = true
        }
        if haptic {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func collapse() {
        collapseTask = nil
        panel.ignoresMouseEvents = true
        withAnimation(.spring(response: 0.34, dampingFraction: 0.9)) {
            model.isExpanded = false
        }
    }
}
