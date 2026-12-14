import AppKit
import os

/// Disk overview, free-space history, cleanup suggestions and large files for the Storage tab.
@MainActor
final class StorageStore: ObservableObject {
    struct Sample: Identifiable {
        let day: Date
        let availableBytes: Int64
        var id: Date { day }
    }

    @Published private(set) var overview: DiskOverview?
    @Published private(set) var history: [Sample] = []
    @Published private(set) var suggestions: [CleanupSuggestion] = []
    @Published private(set) var largeFiles: [LargeFile] = []
    @Published private(set) var isScanning = false
    @Published private(set) var cleaning: Set<String> = []
    /// The suggestion whose Clean button was pressed once and now asks for confirmation.
    @Published var confirming: String?
    @Published private(set) var message: String?

    private static let log = Logger(subsystem: "io.github.abdulsami-sultan.Ledge", category: "Storage")
    private var lastScan: Date?
    private var timer: Timer?
    private let historyKey = "StorageHistory"

    init() {
        if DemoMode.isOn {
            overview = DemoData.disk
            history = DemoData.storageHistory()
            suggestions = DemoData.suggestions()
            largeFiles = DemoData.largeFiles()
            lastScan = Date()
            return
        }
        loadHistory()
        refreshOverview()
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshOverview() }
        }
        // Warm up quietly after launch so results are usually ready when the tab opens.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            self?.scanIfStale()
        }
    }

    /// Space the cleanable suggestions would free.
    var reclaimableBytes: Int64 {
        suggestions.filter(\.isCleanable).compactMap(\.bytes).reduce(0, +)
    }

    /// Change in free space over the last 7 days, if there's history that far back.
    var weeklyChange: Int64? {
        guard let latest = history.last,
              let weekAgo = history.last(where: { $0.day <= latest.day.addingTimeInterval(-6.5 * 86_400) })
        else { return nil }
        return latest.availableBytes - weekAgo.availableBytes
    }

    func scanIfStale() {
        if let lastScan, Date().timeIntervalSince(lastScan) < 600 { return }
        scan()
    }

    func scan() {
        guard !isScanning, !DemoMode.isOn else { return }
        isScanning = true
        message = nil
        refreshOverview()
        let started = Date()

        let found = AsyncStream<CleanupSuggestion> { continuation in
            Task.detached(priority: .utility) {
                _ = StorageScanner.suggestions { continuation.yield($0) }
                continuation.finish()
            }
        }

        Task {
            async let large = LargeFileFinder.find()
            // Merge results in as they arrive, replacing the previous scan's entries.
            var seen = Set<String>()
            for await suggestion in found {
                seen.insert(suggestion.id)
                if let index = suggestions.firstIndex(where: { $0.id == suggestion.id }) {
                    suggestions[index] = suggestion
                } else {
                    suggestions.append(suggestion)
                }
                suggestions.sort { ($0.bytes ?? -1) > ($1.bytes ?? -1) }
            }
            suggestions.removeAll { !seen.contains($0.id) }
            largeFiles = await large
            lastScan = Date()
            isScanning = false

            let summary = suggestions.map { "\($0.title)=\($0.bytes.map(formatBytes) ?? "?")" }.joined(separator: ", ")
            Self.log.notice("Scan took \(Date().timeIntervalSince(started), format: .fixed(precision: 1))s; \(summary, privacy: .public); large files: \(self.largeFiles.count)")
        }
    }

    func requestClean(_ suggestion: CleanupSuggestion) {
        confirming = suggestion.id
    }

    func clean(_ suggestion: CleanupSuggestion) {
        confirming = nil
        guard !DemoMode.isOn else { return }
        cleaning.insert(suggestion.id)
        let before = overview?.availableBytes
        let action = suggestion.action
        Task {
            let result = await Task.detached(priority: .userInitiated) { StorageScanner.perform(action) }.value
            cleaning.remove(suggestion.id)
            refreshOverview()
            if result.failures > 0 {
                message = "\(suggestion.title): \(result.failures) item\(result.failures == 1 ? "" : "s") couldn't be removed"
            } else if case .moveToTrash = action {
                message = "Moved to Trash. Empty the Trash to free the space."
            } else if let before, let after = overview?.availableBytes, after > before {
                message = "Freed \(formatBytes(after - before))"
            } else {
                message = "\(suggestion.title) cleaned"
            }
            lastScan = nil
            scan()
        }
    }

    func reveal(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.open(url.deletingLastPathComponent())
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Overview and history

    func clearHistory() {
        history = []
        UserDefaults.standard.removeObject(forKey: historyKey)
    }

    func refreshOverview() {
        guard !DemoMode.isOn, let overview = StorageScanner.overview() else { return }
        self.overview = overview
        record(overview.availableBytes)
    }

    /// Keeps one sample per day (the latest reading) for the last 30 days.
    private func record(_ availableBytes: Int64) {
        let today = Calendar.current.startOfDay(for: Date())
        history.removeAll { $0.day == today }
        history.append(Sample(day: today, availableBytes: availableBytes))
        history = Array(history.sorted { $0.day < $1.day }.suffix(30))
        let stored = history.map { ["day": $0.day.timeIntervalSince1970, "bytes": Double($0.availableBytes)] }
        UserDefaults.standard.set(stored, forKey: historyKey)
    }

    private func loadHistory() {
        let stored = UserDefaults.standard.array(forKey: historyKey) as? [[String: Double]] ?? []
        history = stored.compactMap { entry in
            guard let day = entry["day"], let bytes = entry["bytes"] else { return nil }
            return Sample(day: Date(timeIntervalSince1970: day), availableBytes: Int64(bytes))
        }
        .sorted { $0.day < $1.day }
    }
}

/// Finds the biggest files in the home folder with Spotlight (fast; no folder walking).
@MainActor
enum LargeFileFinder {
    static func find(minimumBytes: Int64 = 1_000_000_000, limit: Int = 8) async -> [LargeFile] {
        await withCheckedContinuation { continuation in
            let query = NSMetadataQuery()
            query.predicate = NSPredicate(format: "%K > %@", NSMetadataItemFSSizeKey, NSNumber(value: minimumBytes))
            query.searchScopes = [NSMetadataQueryUserHomeScope]

            var observer: NSObjectProtocol?
            var finished = false
            let finish = {
                guard !finished else { return }
                finished = true
                query.stop()
                if let observer { NotificationCenter.default.removeObserver(observer) }

                let library = StorageScanner.home.appendingPathComponent("Library").path
                let trash = StorageScanner.home.appendingPathComponent(".Trash").path
                var files: [LargeFile] = []
                for index in 0..<query.resultCount {
                    guard let item = query.result(at: index) as? NSMetadataItem,
                          let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                          let size = item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber,
                          !path.hasPrefix(library), !path.hasPrefix(trash)
                    else { continue }
                    files.append(LargeFile(url: URL(fileURLWithPath: path), bytes: size.int64Value))
                }
                continuation.resume(returning: Array(files.sorted { $0.bytes > $1.bytes }.prefix(limit)))
            }

            observer = NotificationCenter.default.addObserver(
                forName: .NSMetadataQueryDidFinishGathering, object: query, queue: .main
            ) { _ in
                MainActor.assumeIsolated { finish() }
            }
            guard query.start() else {
                finish()
                return
            }
            // Don't wait forever if Spotlight is busy or disabled.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(15))
                finish()
            }
        }
    }
}
