import AppKit
import Combine
import EventKit
import ServiceManagement

/// Where a permission stands. Checks never trigger a macOS prompt on their own; only the
/// explicit "Allow" / "Check" actions can.
enum PermissionState: Equatable {
    case granted
    case denied
    /// macOS hasn't asked yet (or Ledge hasn't checked yet, for folders).
    case notAsked
    /// Can't tell right now, with the reason (e.g. "Open Music to check").
    case unavailable(String)

    var label: String {
        switch self {
        case .granted: "Allowed"
        case .denied: "Not allowed"
        case .notAsked: "Not asked yet"
        case .unavailable(let reason): reason
        }
    }
}

/// Folders protected by macOS privacy controls (System Settings › Privacy & Security › Files & Folders).
enum ProtectedFolder: String, CaseIterable, Identifiable {
    case documents, desktop, downloads

    var id: String { rawValue }

    var url: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return switch self {
        case .documents: home.appendingPathComponent("Documents")
        case .desktop: home.appendingPathComponent("Desktop")
        case .downloads: home.appendingPathComponent("Downloads")
        }
    }

    var title: String { rawValue.capitalized + " folder" }

    var symbol: String {
        switch self {
        case .documents: "doc.fill"
        case .desktop: "menubar.dock.rectangle"
        case .downloads: "arrow.down.circle.fill"
        }
    }

    var reason: String {
        switch self {
        case .documents, .desktop: "Convert saves images next to originals kept here"
        case .downloads: "Storage finds old downloads to clean up"
        }
    }
}

/// Remembers the result of the last folder read. Reading a folder is the only way to learn
/// its status, and the first read shows a macOS prompt, so Ledge only re-checks folders it
/// already has an answer for (those reads never prompt).
enum FolderAccess {
    private static func key(_ folder: ProtectedFolder) -> String { "FolderAccess.\(folder.rawValue)" }

    static func saved(_ folder: ProtectedFolder) -> PermissionState {
        switch UserDefaults.standard.string(forKey: key(folder)) {
        case "granted": .granted
        case "denied": .denied
        default: .notAsked
        }
    }

    static func record(_ folder: ProtectedFolder, granted: Bool) {
        UserDefaults.standard.set(granted ? "granted" : "denied", forKey: key(folder))
    }

    /// Reads the folder. Shows the macOS prompt if Ledge has never asked.
    @discardableResult
    static func check(_ folder: ProtectedFolder) -> PermissionState {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: folder.url.path)
            record(folder, granted: true)
            return .granted
        } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError {
            record(folder, granted: false)
            return .denied
        } catch {
            return .unavailable("Folder not found")
        }
    }
}

/// Apps Ledge sends Apple Events to.
enum AutomationTarget: String, CaseIterable, Identifiable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"
    case finder = "com.apple.finder"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .music: "Music"
        case .spotify: "Spotify"
        case .finder: "Finder"
        }
    }

    var reason: String {
        switch self {
        case .music, .spotify: "Shows and controls what's playing"
        case .finder: "Empties the Trash when you ask Storage to"
        }
    }

    var appURL: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue) }
    var isInstalled: Bool { appURL != nil }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
}

enum SystemSettingsPane {
    case calendars, automation, filesAndFolders, fullDiskAccess

    var url: URL? {
        let anchor = switch self {
        case .calendars: "Privacy_Calendars"
        case .automation: "Privacy_Automation"
        case .filesAndFolders: "Privacy_FilesAndFolders"
        case .fullDiskAccess: "Privacy_AllFiles"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")
    }

    func open() {
        if let url { NSWorkspace.shared.open(url) }
    }
}

/// Status of everything Ledge asks macOS for, for the Settings window.
@MainActor
final class PermissionCenter: ObservableObject {
    @Published private(set) var calendar: PermissionState = .notAsked
    @Published private(set) var automation: [AutomationTarget: PermissionState] = [:]
    @Published private(set) var folders: [ProtectedFolder: PermissionState] = [:]
    @Published private(set) var fullDiskAccess: PermissionState = .notAsked
    @Published private(set) var loginItem: SMAppService.Status = .notRegistered
    @Published private(set) var isRefreshing = false

    private let calendarStore: CalendarStore
    private var cancellables = Set<AnyCancellable>()

    init(calendarStore: CalendarStore) {
        self.calendarStore = calendarStore
        calendarStore.$access
            .sink { [weak self] _ in self?.refreshCalendar() }
            .store(in: &cancellables)
        // Coming back from System Settings: show the new state.
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    /// Permissions that matter for something you use, and how many are allowed.
    var summary: (allowed: Int, total: Int) {
        // Full Disk Access is optional, so it doesn't count.
        var states = [calendar]
        states += AutomationTarget.allCases.filter(\.isInstalled).compactMap { automation[$0] }
        states += ProtectedFolder.allCases.compactMap { folders[$0] }
        return (states.filter { $0 == .granted }.count, states.count)
    }

    func refresh() {
        refreshCalendar()
        loginItem = SMAppService.mainApp.status
        fullDiskAccess = Self.hasFullDiskAccess() ? .granted : .unavailable("Off")
        for folder in ProtectedFolder.allCases {
            // Only re-read folders that already have an answer; those reads never prompt.
            folders[folder] = FolderAccess.saved(folder) == .notAsked ? .notAsked : FolderAccess.check(folder)
        }
        refreshAutomation(ask: nil)
    }

    private func refreshCalendar() {
        calendar = switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .granted
        case .notDetermined: .notAsked
        case .writeOnly: .unavailable("Add-only access")
        default: .denied
        }
    }

    // MARK: - Actions

    func requestCalendar() {
        calendarStore.requestAccess()
    }

    func checkFolder(_ folder: ProtectedFolder) {
        folders[folder] = FolderAccess.check(folder)
    }

    /// Shows the macOS "Ledge wants to control …" prompt if it hasn't been answered yet.
    func requestAutomation(_ target: AutomationTarget) {
        refreshAutomation(ask: target)
    }

    func launch(_ target: AutomationTarget) {
        guard let url = target.appURL else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { [weak self] _, _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                self?.refreshAutomation(ask: nil)
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        LoginItem.setEnabled(enabled)
        loginItem = SMAppService.mainApp.status
    }

    func openLoginItemsSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Full Disk Access has to be added by hand; show the app so it can be dragged into the list.
    func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    // MARK: - Checks

    /// Asking Apple Events can block, so it runs off the main thread.
    private func refreshAutomation(ask target: AutomationTarget?) {
        let targets = AutomationTarget.allCases.map { ($0, $0.isInstalled, $0.isRunning) }
        Task.detached(priority: .userInitiated) {
            var results: [AutomationTarget: PermissionState] = [:]
            for (candidate, installed, running) in targets {
                guard installed else {
                    results[candidate] = .unavailable("Not installed")
                    continue
                }
                guard running else {
                    results[candidate] = .unavailable("Open \(candidate.name) to check")
                    continue
                }
                results[candidate] = Self.automationState(candidate, ask: candidate == target)
            }
            await MainActor.run { [results] in
                self.automation = results
            }
        }
    }

    nonisolated private static func automationState(_ target: AutomationTarget, ask: Bool) -> PermissionState {
        let descriptor = NSAppleEventDescriptor(bundleIdentifier: target.rawValue)
        guard let address = descriptor.aeDesc else { return .unavailable("Couldn't check") }
        let status = AEDeterminePermissionToAutomateTarget(address, AEEventClass(typeWildCard), AEEventID(typeWildCard), ask)
        switch status {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .denied
        case OSStatus(errAEEventWouldRequireUserConsent): return .notAsked
        case OSStatus(procNotFound): return .unavailable("Open \(target.name) to check")
        default: return .unavailable("Couldn't check")
        }
    }

    /// The privacy database can only be opened with Full Disk Access. Opening it never prompts.
    private static func hasFullDiskAccess() -> Bool {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db").path
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        try? handle.close()
        return true
    }
}
