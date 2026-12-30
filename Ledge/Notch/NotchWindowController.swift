import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// Owns the notch panel and decides when it opens and closes, based on where the pointer is.
@MainActor
final class NotchWindowController {
    let model = NotchViewModel()

    private let panel = NotchPanel()
    private let bezel = BezelGlowController()
    private var cancellables = Set<AnyCancellable>()
    private var screen: NSScreen?
    private var eventMonitors: [Any] = []
    private var collapseTask: Task<Void, Never>?
    /// Drag-pasteboard change count at the last mouse-down. If it changes during a drag,
    /// a real drag-and-drop session (e.g. files from Finder) is in progress.
    private var dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount

    /// A scripted demo is playing; the pointer is ignored so it can't interrupt.
    private var isTouring = false

    /// Extra room around the panel so the drop shadow isn't clipped by the window.
    private let windowPadding: CGFloat = 40

    init() {
        let hostingView = NSHostingView(rootView: NotchContentView(model: model))
        hostingView.sizingOptions = []
        // As the window's own content view, a hosting view resizes the window while its content
        // animates, which can loop until AppKit throws. The panel's size is set in `reposition()`,
        // so keep the hosting view inside a plain container.
        let container = NSView()
        hostingView.autoresizingMask = [.width, .height]
        container.addSubview(hostingView)
        panel.contentView = container
        reposition()
        installEventMonitors()

        model.$lowBatteryWarning
            .sink { [weak self] warning in
                if let warning {
                    self?.bezel.flash(critical: warning.isCritical)
                } else {
                    self?.bezel.hide()
                }
            }
            .store(in: &cancellables)

        // Development flags: -NotchStartTab media|tools|shelf, -NotchStartExpanded YES
        if let tab = UserDefaults.standard.string(forKey: "NotchStartTab").flatMap(NotchViewModel.Tab.init) {
            model.tab = tab
        }
        #if DEBUG
        // -NotchDemoLive timer|glow|peek|drop|speed previews an animation (drop: the Shelf/Convert chooser).
        switch UserDefaults.standard.string(forKey: "NotchDemoLive") {
        case "timer": model.timer.start(minutes: 5)
        case "glow": model.showsChargingGlow = true
        case "peek": model.setPeeking(true) // lasts until the pointer next moves
        case "drop": model.beginDropChoice() // use with -NotchStartExpanded YES
        case "speed": model.speed.start() // runs a real speed test
        default: break
        }
        // -NotchDemoAmbient christmas|newYear|night|... keeps one ambient light on.
        if let id = UserDefaults.standard.string(forKey: "NotchDemoAmbient"),
           let scene = AmbientScene.previews.first(where: { $0.previewID == id }) {
            model.ambient.showPreview(scene, for: nil)
        }
        // -NotchDemoAlert charging|battery|low|low20|music|timer|speed previews a closed-notch alert
        // (low / low20 also show the red screen bezel).
        if let demo = UserDefaults.standard.string(forKey: "NotchDemoAlert") {
            let level = model.battery.level
            let activity: NotchActivity? = switch demo {
            case "charging": .charging(level: level)
            case "battery": .onBattery(level: level)
            case "low", "low20": nil // handled below with the bezel
            case "music": .nowPlaying(title: "Demo", artist: "Ledge", artwork: nil)
            case "timer": .timerFinished
            case "speed": .speedTestDone(downloadMbps: 245)
            default: nil
            }
            if let activity {
                Task { @MainActor [model] in
                    try? await Task.sleep(for: .seconds(1))
                    model.showActivity(activity, for: 8)
                }
            } else if demo == "low" || demo == "low20" {
                Task { @MainActor [model] in
                    try? await Task.sleep(for: .seconds(2))
                    model.warnLowBattery(level: demo == "low" ? 9 : 18)
                }
            }
        }
        #endif
        if UserDefaults.standard.bool(forKey: "NotchStartExpanded") {
            expand(haptic: false)
            // Screenshots with sample data: stay open even if the pointer moves.
            if DemoMode.isOn { isTouring = true }
        }
        #if DEBUG
        // -NotchDemoTour YES plays a scripted tour with sample data (used for the README GIF).
        if UserDefaults.standard.bool(forKey: "NotchDemoTour") {
            playTour()
        }
        #endif
    }

    #if DEBUG
    /// About 27 seconds: closed notch with music, a peek, every tab except Shelf, a simulated
    /// speed test (closing the notch mid-test to show the live view), then the live timer.
    private func playTour() {
        isTouring = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            let model = self.model
            func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
            @MainActor func show(_ tab: NotchViewModel.Tab) {
                withAnimation(.snappy(duration: 0.25)) { model.tab = tab }
            }
            model.tab = .home

            await wait(2.5)
            model.setPeeking(true)
            await wait(1.0)
            self.expand(haptic: false)
            await wait(2.2)
            show(.media)
            await wait(2.0)
            show(.tools)
            await wait(0.6)
            model.timer.start(minutes: 25)
            await wait(1.6)
            show(.convert)
            await wait(1.8)
            show(.storage)
            await wait(2.4)
            show(.speed)
            await wait(1.0)
            model.speed.start()
            await wait(4.4) // connecting, ping and part of the download
            self.collapse()
            await wait(2.6)
            self.expand(haptic: false)
            await wait(4.6) // upload finishes, result settles
            self.collapse()
            await wait(3.0)
            self.isTouring = false
        }
    }
    #endif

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
        guard !isTouring else { return }
        if event.type == .leftMouseDown {
            dragChangeCountAtMouseDown = NSPasteboard(name: .drag).changeCount
            return
        }
        guard let screen else { return }

        let pointer = NSEvent.mouseLocation
        if !model.isExpanded {
            let isNear = peekZone(on: screen).contains(pointer) && !hotZone(on: screen).contains(pointer)
            model.setPeeking(isNear)
        }

        if hotZone(on: screen).contains(pointer) {
            collapseTask?.cancel()
            collapseTask = nil
            guard !model.isExpanded else { return }

            if event.type == .leftMouseDragged {
                // Ignore window drags / text selections; only open for real drag-and-drop.
                let isDropSession = NSPasteboard(name: .drag).changeCount != dragChangeCountAtMouseDown
                guard isDropSession else { return }
                if dragContainsImages() {
                    model.beginDropChoice()
                } else {
                    model.tab = .shelf
                }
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

    private func dragContainsImages() -> Bool {
        NSPasteboard(name: .drag).canReadObject(forClasses: [NSURL.self], options: [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ])
    }

    /// The area that opens / keeps open the notch: the closed notch (plus anything shown beside it)
    /// when closed, the full panel when open.
    private func hotZone(on screen: NSScreen) -> NSRect {
        let size = model.isExpanded
            ? model.expandedSize
            : CGSize(width: model.closedWidth + 24, height: model.notchSize.height + 6)
        return topCenteredRect(size, on: screen)
    }

    /// Around the closed notch: entering it makes the notch "peek" as a hint.
    private func peekZone(on screen: NSScreen) -> NSRect {
        topCenteredRect(CGSize(width: model.closedWidth + 140, height: model.notchSize.height + 40), on: screen)
    }

    private func topCenteredRect(_ size: CGSize, on screen: NSScreen) -> NSRect {
        NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height,
            width: size.width,
            height: size.height + 1 // include the very top pixel row
        )
    }

    // MARK: - State changes

    private func expand(haptic: Bool) {
        panel.ignoresMouseEvents = false
        model.setPeeking(false)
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
        model.cancelDropChoice()
    }
}
