import AppKit
import EventKit

/// Sample data for screenshots and the README demo, so nothing personal ends up in them
/// (calendar, clipboard, music, files, network). Debug builds only:
/// `-NotchDemoData YES`, or `-NotchDemoTour YES` which also plays a scripted tour.
/// While it's on, stores show this data and don't read or save the real thing.
enum DemoMode {
    static let isOn: Bool = {
        #if DEBUG
        let defaults = UserDefaults.standard
        return defaults.bool(forKey: "NotchDemoData") || defaults.bool(forKey: "NotchDemoTour")
        #else
        return false
        #endif
    }()

    /// No sample music, so the notch goes idle and shows the light from `-NotchDemoAmbient`.
    static let isQuiet = UserDefaults.standard.string(forKey: "NotchDemoAmbient") != nil
}

enum DemoData {
    // MARK: Calendar

    static func events(in store: EKEventStore) -> [EKEvent] {
        let now = Date()
        let calendar = Calendar.current
        let work = demoCalendar("Work", color: .systemBlue, in: store)
        let personal = demoCalendar("Personal", color: .systemOrange, in: store)

        func event(_ title: String, start: Date, minutes: Int, in eventCalendar: EKCalendar) -> EKEvent {
            let event = EKEvent(eventStore: store)
            event.title = title
            event.startDate = start
            event.endDate = start.addingTimeInterval(Double(minutes) * 60)
            event.calendar = eventCalendar
            return event
        }

        let roundedNow = calendar.date(bySetting: .second, value: 0, of: now) ?? now
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        return [
            event("Design review", start: roundedNow.addingTimeInterval(-15 * 60), minutes: 45, in: work),
            event("Lunch with Sam", start: roundedNow.addingTimeInterval(95 * 60), minutes: 60, in: personal),
            event("Ship Ledge 1.0", start: tomorrow.addingTimeInterval(10 * 3600), minutes: 30, in: work),
        ]
    }

    private static func demoCalendar(_ title: String, color: NSColor, in store: EKEventStore) -> EKCalendar {
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = title
        calendar.color = color
        return calendar
    }

    // MARK: Clipboard

    static let clipboard = [
        "Notch tour: hover, peek, then drop a file",
        "https://github.com/AbdulSami-Sultan/ledge-mac",
        "#FF9F0A",
        "git commit -m \"Add Speed tab\"",
    ]

    // MARK: Music

    static func nowPlaying() -> NowPlaying {
        NowPlaying(source: .music, title: "Midnight Drive", artist: "Neon Coast", album: "Afterglow",
                   isPlaying: true, duration: 214, position: 63, fetchedAt: Date())
    }

    /// Generated album art: a warm gradient with a soft circle, no real cover.
    static func artwork() -> NSImage {
        NSImage(size: NSSize(width: 200, height: 200), flipped: false) { rect in
            NSGradient(colors: [.systemPink, .systemOrange, .systemYellow])?.draw(in: rect, angle: 45)
            NSColor.white.withAlphaComponent(0.25).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 50, dy: 50).offsetBy(dx: 25, dy: -20)).fill()
            NSColor.black.withAlphaComponent(0.2).setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 80, dy: 80).offsetBy(dx: -30, dy: 30)).fill()
            return true
        }
    }

    // MARK: Storage

    static let disk = DiskOverview(name: "Macintosh HD", totalBytes: 494_380_000_000, availableBytes: 138_600_000_000)

    /// Two weeks of free space drifting down, with a cleanup a few days ago.
    static func storageHistory() -> [StorageStore.Sample] {
        let today = Calendar.current.startOfDay(for: Date())
        let gigabytes: [Double] = [151, 149, 148, 146, 143, 141, 129, 126, 124, 142, 141, 140, 139, 138.6]
        return gigabytes.enumerated().map { index, value in
            StorageStore.Sample(day: today.addingTimeInterval(-Double(gigabytes.count - 1 - index) * 86_400),
                                availableBytes: Int64(value * 1_000_000_000))
        }
    }

    static func suggestions() -> [CleanupSuggestion] {
        let home = StorageScanner.home
        let library = home.appendingPathComponent("Library")
        let xcode = library.appendingPathComponent("Developer/Xcode")
        func gigabytes(_ value: Double) -> Int64 { Int64(value * 1_000_000_000) }
        return [
            .init(kind: .derivedData, title: "Xcode build data", detail: "DerivedData; Xcode rebuilds it on the next build",
                  symbol: "hammer.fill", bytes: gigabytes(18.4), location: xcode.appendingPathComponent("DerivedData"), action: .deletePermanently([])),
            .init(kind: .caches, title: "App caches", detail: "Apps rebuild these as needed. Quit apps first.",
                  symbol: "shippingbox.fill", bytes: gigabytes(9.7), location: library.appendingPathComponent("Caches"), action: .deletePermanently([])),
            .init(kind: .oldDownloads, title: "Old downloads", detail: "14 items added more than 30 days ago",
                  symbol: "arrow.down.circle.fill", bytes: gigabytes(6.2), location: home.appendingPathComponent("Downloads"), action: .moveToTrash([])),
            .init(kind: .deviceSupport, title: "Device support files", detail: "Re-created when you next connect a device",
                  symbol: "iphone.gen3", bytes: gigabytes(5.1), location: xcode.appendingPathComponent("iOS DeviceSupport"), action: .deletePermanently([])),
            .init(kind: .simulators, title: "Old simulators", detail: "3 simulators for runtimes no longer installed",
                  symbol: "ipad.and.iphone", bytes: gigabytes(3.3), location: library.appendingPathComponent("Developer/CoreSimulator/Devices"), action: .deleteSimulators([])),
            .init(kind: .archives, title: "Xcode archives", detail: "Needed to symbolicate crash reports; review before deleting",
                  symbol: "archivebox", bytes: gigabytes(2.1), location: xcode.appendingPathComponent("Archives"), action: .reviewOnly),
            .init(kind: .packageCaches, title: "Package manager caches", detail: "npm, Gradle, CocoaPods and pip download caches",
                  symbol: "archivebox.fill", bytes: gigabytes(1.8), location: home, action: .deletePermanently([])),
            .init(kind: .trash, title: "Trash", detail: "12 items waiting to be deleted",
                  symbol: "trash.fill", bytes: gigabytes(1.2), location: home.appendingPathComponent(".Trash"), action: .emptyTrash),
            .init(kind: .logs, title: "Logs", detail: "Diagnostic logs from apps and the system",
                  symbol: "doc.text.fill", bytes: 240_000_000, location: library.appendingPathComponent("Logs"), action: .deletePermanently([])),
        ]
    }

    static func largeFiles() -> [LargeFile] {
        let home = StorageScanner.home
        return [
            LargeFile(url: home.appendingPathComponent("Movies/Iceland Trip 4K.mov"), bytes: 7_800_000_000),
            LargeFile(url: home.appendingPathComponent("Downloads/ubuntu-24.04-desktop-arm64.iso"), bytes: 3_100_000_000),
            LargeFile(url: home.appendingPathComponent("Documents/Backups/Photos Archive.zip"), bytes: 2_400_000_000),
        ]
    }

    // MARK: Network

    static let localConnection: LocalConnection = {
        var connection = LocalConnection()
        connection.kind = .wifi
        connection.interfaceName = "en0"
        connection.localIP = "192.168.1.24"
        connection.rssi = -52
        connection.noise = -92
        connection.linkRateMbps = 1200
        connection.band = "5 GHz"
        connection.channel = 44
        return connection
    }()

    /// 203.0.113.0/24 is reserved for documentation, so this is nobody's address.
    static let publicConnection = PublicConnection(
        ip: "203.0.113.42", isp: "Example Fiber", city: "Amsterdam", region: "North Holland",
        country: "Netherlands", server: "AMS"
    )

    static let speedResult = SpeedTestStore.Result(
        pingMs: 9, jitterMs: 1.8, downloadMbps: 486, uploadMbps: 94,
        date: Date().addingTimeInterval(-180), dataUsed: 742_000_000
    )
}
