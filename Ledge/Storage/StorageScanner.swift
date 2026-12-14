import AppKit
import Foundation
import os

struct DiskOverview: Sendable {
    let name: String
    let totalBytes: Int64
    /// Space available for new files, including purgeable space macOS can free on demand.
    let availableBytes: Int64

    var usedBytes: Int64 { max(0, totalBytes - availableBytes) }
}

/// What a "Clean" button does for a suggestion.
enum CleanupAction: Sendable {
    /// Regenerable data (caches, build products): deleted permanently to free space now.
    case deletePermanently([URL])
    /// User files (old downloads): moved to the Trash so they can be recovered.
    case moveToTrash([URL])
    /// Empties the Trash through Finder.
    case emptyTrash
    /// Deletes Xcode simulators whose runtime is no longer installed.
    case deleteSimulators([String])
    /// Shown for information only; the user reviews it in Finder.
    case reviewOnly
}

struct CleanupSuggestion: Identifiable, Sendable {
    enum Kind: String, Sendable {
        case trash, caches, logs, derivedData, deviceSupport, simulators, packageCaches, oldDownloads, archives
    }

    let kind: Kind
    let title: String
    let detail: String
    let symbol: String
    /// nil when the size can't be measured (for example the Trash without Full Disk Access).
    let bytes: Int64?
    let location: URL
    let action: CleanupAction

    var id: String { kind.rawValue }

    var isCleanable: Bool {
        if case .reviewOnly = action { return false }
        return true
    }

    /// Wording for the confirm button.
    var confirmVerb: String {
        switch action {
        case .moveToTrash: "Move to Trash"
        case .emptyTrash: "Empty Trash"
        default: "Delete"
        }
    }
}

struct LargeFile: Identifiable, Sendable {
    let url: URL
    let bytes: Int64
    var id: URL { url }
}

/// Measures disk usage and finds space that's safe to reclaim. All methods are synchronous
/// and slow-ish; call them off the main thread.
enum StorageScanner {
    static let home = FileManager.default.homeDirectoryForCurrentUser

    static func overview() -> DiskOverview? {
        let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: [
            .volumeLocalizedNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey,
        ])
        guard let total = values?.volumeTotalCapacity,
              let available = values?.volumeAvailableCapacityForImportantUsage
        else { return nil }
        return DiskOverview(name: values?.volumeLocalizedName ?? "Macintosh HD", totalBytes: Int64(total), availableBytes: available)
    }

    /// Runs every check in parallel and reports each result as soon as it's ready
    /// (small folders finish in seconds; app caches can take much longer).
    static func suggestions(onFound: @escaping @Sendable (CleanupSuggestion) -> Void = { _ in }) -> [CleanupSuggestion] {
        let library = home.appendingPathComponent("Library")
        let xcode = library.appendingPathComponent("Developer/Xcode")

        // Each check is independent, so they run in parallel.
        let checks: [@Sendable () -> CleanupSuggestion?] = [
            { trashSuggestion() },
            { folderContents(library.appendingPathComponent("Caches"), kind: .caches, title: "App caches",
                             detail: "Apps rebuild these as needed. Quit apps first.", symbol: "shippingbox.fill") },
            { folderContents(library.appendingPathComponent("Logs"), kind: .logs, title: "Logs",
                             detail: "Diagnostic logs from apps and the system", symbol: "doc.text.fill") },
            { folderContents(xcode.appendingPathComponent("DerivedData"), kind: .derivedData, title: "Xcode build data",
                             detail: "DerivedData; Xcode rebuilds it on the next build", symbol: "hammer.fill") },
            { deviceSupportSuggestion(xcode: xcode) },
            { simulatorSuggestion(library: library) },
            { packageCacheSuggestion() },
            { archivesSuggestion(xcode: xcode) },
            { oldDownloadsSuggestion() },
        ]
        let results = OSAllocatedUnfairLock(initialState: [CleanupSuggestion]())
        DispatchQueue.concurrentPerform(iterations: checks.count) { index in
            if let suggestion = checks[index]() {
                results.withLock { $0.append(suggestion) }
                onFound(suggestion)
            }
        }
        // Biggest first; unknown sizes (Trash without access) last.
        return results.withLock { $0 }.sorted { ($0.bytes ?? -1) > ($1.bytes ?? -1) }
    }

    // MARK: - Checks

    /// Reading ~/.Trash needs Full Disk Access; without it we can still offer to empty it.
    private static func trashSuggestion() -> CleanupSuggestion? {
        let trash = home.appendingPathComponent(".Trash")
        guard let items = children(of: trash) else {
            return .init(kind: .trash, title: "Trash", detail: "Size needs Full Disk Access",
                         symbol: "trash.fill", bytes: nil, location: trash, action: .emptyTrash)
        }
        let bytes = totalSize(of: items)
        guard bytes > 0 else { return nil }
        return .init(kind: .trash, title: "Trash", detail: "\(items.count) items waiting to be deleted",
                     symbol: "trash.fill", bytes: bytes, location: trash, action: .emptyTrash)
    }

    private static func folderContents(
        _ folder: URL, kind: CleanupSuggestion.Kind, title: String, detail: String, symbol: String
    ) -> CleanupSuggestion? {
        guard let items = children(of: folder), !items.isEmpty else { return nil }
        let bytes = totalSize(of: items)
        guard bytes > 0 else { return nil }
        return .init(kind: kind, title: title, detail: detail, symbol: symbol,
                     bytes: bytes, location: folder, action: .deletePermanently(items))
    }

    private static func deviceSupportSuggestion(xcode: URL) -> CleanupSuggestion? {
        let items = ["iOS DeviceSupport", "watchOS DeviceSupport", "tvOS DeviceSupport", "visionOS DeviceSupport"]
            .flatMap { children(of: xcode.appendingPathComponent($0)) ?? [] }
        let bytes = totalSize(of: items)
        guard bytes > 0 else { return nil }
        return .init(kind: .deviceSupport, title: "Device support files",
                     detail: "Re-created when you next connect a device", symbol: "iphone.gen3",
                     bytes: bytes, location: xcode.appendingPathComponent("iOS DeviceSupport"),
                     action: .deletePermanently(items))
    }

    private static func simulatorSuggestion(library: URL) -> CleanupSuggestion? {
        guard let simulators = unavailableSimulators(), !simulators.isEmpty else { return nil }
        let devices = library.appendingPathComponent("Developer/CoreSimulator/Devices")
        let bytes = totalSize(of: simulators.map { devices.appendingPathComponent($0) })
        return .init(kind: .simulators, title: "Old simulators",
                     detail: "\(simulators.count) simulators for runtimes no longer installed",
                     symbol: "ipad.and.iphone", bytes: bytes, location: devices,
                     action: .deleteSimulators(simulators))
    }

    private static func packageCacheSuggestion() -> CleanupSuggestion? {
        let caches = [".npm/_cacache", ".gradle/caches", ".cocoapods/repos", ".cache/pip"]
            .map { home.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let bytes = totalSize(of: caches)
        guard bytes > 0 else { return nil }
        return .init(kind: .packageCaches, title: "Package manager caches",
                     detail: "npm, Gradle, CocoaPods and pip download caches", symbol: "archivebox.fill",
                     bytes: bytes, location: home, action: .deletePermanently(caches))
    }

    private static func archivesSuggestion(xcode: URL) -> CleanupSuggestion? {
        let archives = xcode.appendingPathComponent("Archives")
        guard let items = children(of: archives) else { return nil }
        let bytes = totalSize(of: items)
        guard bytes > 0 else { return nil }
        return .init(kind: .archives, title: "Xcode archives",
                     detail: "Needed to symbolicate crash reports; review before deleting",
                     symbol: "archivebox", bytes: bytes, location: archives, action: .reviewOnly)
    }

    private static func oldDownloadsSuggestion() -> CleanupSuggestion? {
        guard let old = oldDownloads(olderThanDays: 30), !old.isEmpty else { return nil }
        return .init(kind: .oldDownloads, title: "Old downloads",
                     detail: "\(old.count) items added more than 30 days ago", symbol: "arrow.down.circle.fill",
                     bytes: totalSize(of: old), location: home.appendingPathComponent("Downloads"),
                     action: .moveToTrash(old))
    }

    // MARK: - Cleaning

    struct CleanResult: Sendable {
        let failures: Int
    }

    static func perform(_ action: CleanupAction) -> CleanResult {
        let fileManager = FileManager.default
        var failures = 0
        switch action {
        case .deletePermanently(let urls):
            for url in urls {
                do { try fileManager.removeItem(at: url) } catch { failures += 1 }
            }
        case .moveToTrash(let urls):
            for url in urls {
                do { try fileManager.trashItem(at: url, resultingItemURL: nil) } catch { failures += 1 }
            }
        case .emptyTrash:
            var error: NSDictionary?
            NSAppleScript(source: "tell application \"Finder\" to empty trash")?.executeAndReturnError(&error)
            if error != nil { failures = 1 }
        case .deleteSimulators(let identifiers):
            if run("/usr/bin/xcrun", ["simctl", "delete"] + identifiers) == nil { failures = 1 }
        case .reviewOnly:
            break
        }
        return CleanResult(failures: failures)
    }

    // MARK: - Helpers

    /// Top-level items of a folder, or nil if it doesn't exist or can't be read.
    private static func children(of folder: URL) -> [URL]? {
        try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [])
    }

    /// Measures items in parallel; big folders (caches, Xcode data) have many independent children.
    static func totalSize(of urls: [URL]) -> Int64 {
        guard urls.count > 1 else { return urls.first.map(allocatedSize) ?? 0 }
        let total = OSAllocatedUnfairLock(initialState: Int64(0))
        DispatchQueue.concurrentPerform(iterations: urls.count) { index in
            let size = allocatedSize(of: urls[index])
            total.withLock { $0 += size }
        }
        return total.withLock { $0 }
    }

    /// Space a file or folder takes on disk (allocated size, so it matches what Finder reports).
    static func allocatedSize(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isDirectoryKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        if values.isDirectory != true {
            return Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
        guard let enumerator = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }
        ) else { return 0 }
        var total: Int64 = 0
        while let item = enumerator.nextObject() as? URL {
            guard let itemValues = try? item.resourceValues(forKeys: keys), itemValues.isRegularFile == true else { continue }
            total += Int64(itemValues.totalFileAllocatedSize ?? itemValues.fileAllocatedSize ?? 0)
        }
        return total
    }

    private static func oldDownloads(olderThanDays days: Int) -> [URL]? {
        let downloads = home.appendingPathComponent("Downloads")
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey]
        let items: [URL]
        do {
            items = try FileManager.default.contentsOfDirectory(
                at: downloads, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
            )
            FolderAccess.record(.downloads, granted: true)
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
            FolderAccess.record(.downloads, granted: false)
            return nil
        } catch {
            return nil
        }
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        return items.filter { item in
            let values = try? item.resourceValues(forKeys: Set(keys))
            guard let added = values?.addedToDirectoryDate ?? values?.creationDate else { return false }
            return added < cutoff
        }
    }

    /// UDIDs of simulators whose runtime is gone (`simctl list devices unavailable`).
    private static func unavailableSimulators() -> [String]? {
        let devices = home.appendingPathComponent("Library/Developer/CoreSimulator/Devices")
        guard FileManager.default.fileExists(atPath: devices.path),
              let output = run("/usr/bin/xcrun", ["simctl", "list", "devices", "unavailable", "-j"]),
              let json = try? JSONSerialization.jsonObject(with: output) as? [String: Any],
              let runtimes = json["devices"] as? [String: [[String: Any]]]
        else { return nil }
        return runtimes.values.flatMap { $0 }.compactMap { $0["udid"] as? String }
    }

    /// Runs a command and returns its output, or nil if it failed or took longer than 20 seconds.
    private static func run(_ path: String, _ arguments: [String]) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }

        let watchdog = DispatchWorkItem { [process] in
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: watchdog)
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()
        return process.terminationStatus == 0 ? output : nil
    }
}
