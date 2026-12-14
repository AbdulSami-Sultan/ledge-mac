import ServiceManagement
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case permissions, features, data, about

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .permissions: "hand.raised.fill"
        case .features: "square.grid.2x2.fill"
        case .data: "externaldrive.fill"
        case .about: "info.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .permissions: .blue
        case .features: .purple
        case .data: .orange
        case .about: .gray
        }
    }
}

final class SettingsNavigation: ObservableObject {
    @Published var section: SettingsSection = .permissions
}

/// The Ledge Settings window: permissions, features, saved data and about.
struct SettingsView: View {
    @ObservedObject var navigation: SettingsNavigation
    @ObservedObject var permissions: PermissionCenter
    let model: NotchViewModel

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $navigation.section) { section in
                Label {
                    Text(section.title)
                } icon: {
                    SettingsIcon(symbol: section.symbol, tint: section.tint, size: 20)
                }
                .tag(section)
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 180, max: 220)
        } detail: {
            Group {
                switch navigation.section {
                case .permissions: PermissionsPage(permissions: permissions)
                case .features: FeaturesPage()
                case .data: DataPage(model: model, shelf: model.shelf, clipboard: model.clipboard,
                                     storage: model.storage, speed: model.speed)
                case .about: AboutPage()
                }
            }
            .navigationTitle(navigation.section.title)
        }
        .frame(minWidth: 680, minHeight: 500)
    }
}

/// Rounded-square icon like System Settings uses.
struct SettingsIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.25, style: .continuous).fill(tint.gradient))
    }
}

// MARK: - Permissions

private struct PermissionsPage: View {
    @ObservedObject var permissions: PermissionCenter

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    let summary = permissions.summary
                    Gauge(value: Double(summary.allowed), in: 0...Double(max(summary.total, 1))) {
                        EmptyView()
                    } currentValueLabel: {
                        Text("\(summary.allowed)")
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                    .tint(summary.allowed == summary.total ? .green : .orange)
                    .scaleEffect(0.8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(summary.allowed) of \(summary.total) allowed")
                            .font(.headline)
                        Text("Ledge only asks for what a feature needs. Anything not allowed just turns that part off.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        permissions.refresh()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                }
            }

            Section("Calendar") {
                PermissionRow(symbol: "calendar", tint: .red, title: "Calendars",
                              detail: "Shows your next events on Home", state: permissions.calendar) {
                    switch permissions.calendar {
                    case .notAsked:
                        Button("Allow…") { permissions.requestCalendar() }
                    case .denied, .unavailable:
                        Button("Open Settings") { SystemSettingsPane.calendars.open() }
                    case .granted:
                        EmptyView()
                    }
                }
            }

            Section {
                ForEach(AutomationTarget.allCases) { target in
                    let state = permissions.automation[target] ?? .unavailable("Checking…")
                    PermissionRow(symbol: symbol(for: target), tint: tint(for: target), title: target.name,
                                  detail: target.reason, state: state) {
                        switch state {
                        case .notAsked:
                            Button("Allow…") { permissions.requestAutomation(target) }
                        case .denied:
                            Button("Open Settings") { SystemSettingsPane.automation.open() }
                        case .unavailable where target.isInstalled && !target.isRunning:
                            Button("Open \(target.name)") { permissions.launch(target) }
                        default:
                            EmptyView()
                        }
                    }
                }
            } header: {
                Text("Automation")
            } footer: {
                Text("macOS only lists an app under Automation after Ledge has asked to control it.")
            }

            Section {
                ForEach(ProtectedFolder.allCases) { folder in
                    let state = permissions.folders[folder] ?? .notAsked
                    PermissionRow(symbol: folder.symbol, tint: .blue, title: folder.title,
                                  detail: folder.reason, state: state) {
                        switch state {
                        case .notAsked:
                            Button("Check…") { permissions.checkFolder(folder) }
                                .help("macOS may ask whether Ledge can access this folder")
                        case .denied:
                            Button("Open Settings") { SystemSettingsPane.filesAndFolders.open() }
                        default:
                            EmptyView()
                        }
                    }
                }
            } header: {
                Text("Files & Folders")
            } footer: {
                Text("Ledge can't see a folder's setting without opening it, so it checks only when you click Check.")
            }

            Section {
                PermissionRow(symbol: "lock.shield.fill", tint: .gray, title: "Full Disk Access",
                              detail: "Optional. Lets Storage measure the Trash.", state: permissions.fullDiskAccess) {
                    if permissions.fullDiskAccess != .granted {
                        HStack(spacing: 6) {
                            Button("Show Ledge") { permissions.revealApp() }
                                .help("Drag Ledge into the Full Disk Access list")
                            Button("Open Settings") { SystemSettingsPane.fullDiskAccess.open() }
                        }
                    }
                }
            } header: {
                Text("Optional")
            } footer: {
                Text("To allow it, click + in System Settings › Full Disk Access and choose Ledge, or drag it into the list.")
            }

            Section("Startup") {
                LoginItemRow(permissions: permissions)
            }
        }
        .formStyle(.grouped)
        .onAppear { permissions.refresh() }
    }

    private func symbol(for target: AutomationTarget) -> String {
        switch target {
        case .music: "music.note"
        case .spotify: "waveform"
        case .finder: "face.smiling"
        }
    }

    private func tint(for target: AutomationTarget) -> Color {
        switch target {
        case .music: .pink
        case .spotify: .green
        case .finder: .blue
        }
    }
}

private struct PermissionRow<Actions: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let state: PermissionState
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .layoutPriority(-1)
            Spacer(minLength: 8)
            StatusBadge(state: state)
            actions()
                .controlSize(.small)
                .fixedSize()
        }
        .padding(.vertical, 2)
    }
}

struct StatusBadge: View {
    let state: PermissionState

    var body: some View {
        Label(state.label, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.14)))
            .fixedSize()
    }

    private var symbol: String {
        switch state {
        case .granted: "checkmark.circle.fill"
        case .denied: "xmark.circle.fill"
        case .notAsked: "questionmark.circle.fill"
        case .unavailable: "minus.circle.fill"
        }
    }

    private var color: Color {
        switch state {
        case .granted: .green
        case .denied: .red
        case .notAsked: .orange
        case .unavailable: .secondary
        }
    }
}

private struct LoginItemRow: View {
    @ObservedObject var permissions: PermissionCenter

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: "power", tint: .indigo)
            VStack(alignment: .leading, spacing: 2) {
                Text("Launch at Login")
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(permissions.loginItem == .requiresApproval ? .orange : .secondary)
            }
            Spacer()
            if permissions.loginItem == .requiresApproval {
                Button("Open Settings") { permissions.openLoginItemsSettings() }
                    .controlSize(.small)
            }
            Toggle("", isOn: Binding(
                get: { permissions.loginItem == .enabled || permissions.loginItem == .requiresApproval },
                set: { permissions.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
    }

    private var detail: String {
        switch permissions.loginItem {
        case .enabled: "Ledge opens when you log in"
        case .requiresApproval: "Waiting for approval in System Settings › Login Items"
        case .notFound: "Unavailable for this copy of Ledge"
        default: "Off"
        }
    }
}

// MARK: - Features

private struct FeaturesPage: View {
    var body: some View {
        Form {
            Section {
                ForEach(NotchViewModel.Tab.allCases) { tab in
                    FeatureRow(symbol: tab.symbol, tint: tab.tint, title: tab.title, detail: tab.summary)
                }
            } header: {
                Text("Tabs")
            } footer: {
                Text("Hover over the notch to open the panel, then pick a tab. Drag files or images onto the notch to drop them on the Shelf or convert them.")
            }

            Section("In the closed notch") {
                FeatureRow(symbol: "music.note", tint: .pink, title: "Live music",
                           detail: "Spinning artwork and an equalizer while Music or Spotify plays")
                FeatureRow(symbol: "timer", tint: .orange, title: "Live timer",
                           detail: "Countdown beside the camera while a timer runs")
                FeatureRow(symbol: "speedometer", tint: .cyan, title: "Live speed test",
                           detail: "Progress ring and current speed while a test runs")
                FeatureRow(symbol: "bolt.fill", tint: .green, title: "Charging",
                           detail: "A glow under the notch while charging, and alerts when you plug in or unplug")
                FeatureRow(symbol: "battery.25percent", tint: .red, title: "Low battery",
                           detail: "\"Connect to charger\" and a red screen edge at 20%, 10% and 5%")
                FeatureRow(symbol: "hand.point.up.fill", tint: .gray, title: "Peek",
                           detail: "The notch swells slightly when the pointer comes near")
            }
        }
        .formStyle(.grouped)
    }
}

private struct FeatureRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Data

private struct DataPage: View {
    let model: NotchViewModel
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var storage: StorageStore
    @ObservedObject var speed: SpeedTestStore
    @State private var pendingClear: DataItem?

    enum DataItem: String, Identifiable {
        case shelf, clipboard, history, speed
        var id: String { rawValue }
    }

    var body: some View {
        Form {
            Section {
                DataRow(symbol: "tray.full.fill", tint: .blue, title: "Shelf",
                        detail: shelf.items.isEmpty ? "Empty" : "\(shelf.items.count) file\(shelf.items.count == 1 ? "" : "s") · references only, your files aren't copied",
                        canClear: !shelf.items.isEmpty) { pendingClear = .shelf }
                DataRow(symbol: "doc.on.clipboard.fill", tint: .teal, title: "Clipboard history",
                        detail: clipboard.items.isEmpty ? "Empty" : "\(clipboard.items.count) item\(clipboard.items.count == 1 ? "" : "s") · in memory only, gone when Ledge quits",
                        canClear: !clipboard.items.isEmpty) { pendingClear = .clipboard }
                DataRow(symbol: "chart.xyaxis.line", tint: .orange, title: "Free-space history",
                        detail: storage.history.isEmpty ? "Empty" : "\(storage.history.count) day\(storage.history.count == 1 ? "" : "s") of free-space readings",
                        canClear: !storage.history.isEmpty) { pendingClear = .history }
                DataRow(symbol: "speedometer", tint: .cyan, title: "Last speed test",
                        detail: speedDetail, canClear: speed.lastResult != nil) { pendingClear = .speed }
            } header: {
                Text("Saved by Ledge")
            } footer: {
                Text("Everything stays on this Mac. Clearing removes Ledge's copy only.")
            }

            Section("Speed test") {
                Toggle("Hide my public IP and location", isOn: $speed.hidesIP)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(dialogTitle, isPresented: Binding(get: { pendingClear != nil }, set: { if !$0 { pendingClear = nil } }),
                            presenting: pendingClear) { item in
            Button("Clear", role: .destructive) { clear(item) }
        } message: { _ in
            Text("This can't be undone.")
        }
    }

    private var speedDetail: String {
        guard let result = speed.lastResult else { return "None" }
        let date = result.date.formatted(date: .abbreviated, time: .shortened)
        return "\(formatSpeed(result.downloadMbps)) ↓ / \(formatSpeed(result.uploadMbps)) ↑ Mbps · \(date)"
    }

    private var dialogTitle: String {
        switch pendingClear {
        case .shelf: "Remove all files from the Shelf?"
        case .clipboard: "Clear clipboard history?"
        case .history: "Clear free-space history?"
        case .speed: "Clear the last speed test?"
        case nil: ""
        }
    }

    private func clear(_ item: DataItem) {
        switch item {
        case .shelf: shelf.clear()
        case .clipboard: clipboard.clear()
        case .history: storage.clearHistory()
        case .speed: speed.clearLastResult()
        }
    }
}

private struct DataRow: View {
    let symbol: String
    let tint: Color
    let title: String
    let detail: String
    let canClear: Bool
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Clear…", action: onClear)
                .controlSize(.small)
                .disabled(!canClear)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - About

private struct AboutPage: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(short) (\(build))"
    }

    var body: some View {
        VStack(spacing: 14) {
            LedgeBadge()
                .frame(width: 96, height: 96)
            Text("Ledge")
                .font(.largeTitle.weight(.semibold))
            Text(version)
                .foregroundStyle(.secondary)
            Text("A small utility that lives in your MacBook's notch.")
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Link(destination: URL(string: "https://github.com/AbdulSami-Sultan/ledge-mac")!) {
                    Label("Source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                .buttonStyle(.bordered)
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Quit Ledge", systemImage: "power")
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 6)
            Text("MIT License")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Ledge's mark: the top of a dark screen with a notch, glowing softly.
private struct LedgeBadge: View {
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1)
            NotchShape(topRadius: 5, bottomRadius: 12)
                .fill(.black)
                .frame(width: 50, height: 20)
                .shadow(color: .cyan.opacity(0.6), radius: 8, y: 2)
                .padding(.top, 1)
            HStack(spacing: 5) {
                Circle().fill(.cyan).frame(width: 6, height: 6)
                Capsule().fill(.white.opacity(0.85)).frame(width: 18, height: 4)
            }
            .padding(.top, 8)
        }
        .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
    }
}
