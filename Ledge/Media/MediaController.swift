import AppKit

/// Snapshot of what Music or Spotify is playing.
struct NowPlaying: Equatable, Sendable {
    enum Source: String, CaseIterable, Sendable {
        case music = "Music"
        case spotify = "Spotify"

        var bundleID: String {
            switch self {
            case .music: "com.apple.Music"
            case .spotify: "com.spotify.client"
            }
        }
    }

    var source: Source
    var title: String
    var artist: String
    var album: String
    var isPlaying: Bool
    var duration: TimeInterval
    var position: TimeInterval
    var fetchedAt: Date

    var id: String { "\(source.rawValue)|\(title)|\(artist)|\(album)" }

    /// Playback position extrapolated from the last poll, so the progress bar moves smoothly.
    func position(at date: Date) -> TimeInterval {
        guard isPlaying else { return position }
        return min(duration, position + date.timeIntervalSince(fetchedAt))
    }
}

/// Reads and controls Music / Spotify through AppleScript.
///
/// macOS no longer lets third-party apps read the system-wide "Now Playing" info, so Ledge talks
/// to the two most common players directly. The first time, macOS asks the user to allow Ledge
/// to control each app (System Settings › Privacy & Security › Automation).
@MainActor
final class MediaController: ObservableObject {
    @Published private(set) var nowPlaying: NowPlaying?
    @Published private(set) var artwork: NSImage?
    /// The user declined Automation access for a running player.
    @Published private(set) var isAccessDenied = false

    private let queue = DispatchQueue(label: "Ledge.media", qos: .userInitiated)
    private var timer: Timer?
    private var artworkTrackID: String?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        if DemoMode.isOn {
            if nowPlaying == nil && !DemoMode.isQuiet {
                nowPlaying = DemoData.nowPlaying()
                artwork = DemoData.artwork()
            }
            return
        }
        // Only talk to players that are already open; scripting a closed app would launch it.
        let running = NowPlaying.Source.allCases.filter {
            !NSRunningApplication.runningApplications(withBundleIdentifier: $0.bundleID).isEmpty
        }
        guard !running.isEmpty else {
            apply(nil, denied: false)
            return
        }

        queue.async { [weak self] in
            var tracks: [NowPlaying] = []
            var denied = false
            for source in running {
                switch MediaScripts.fetch(source) {
                case .success(let track?): tracks.append(track)
                case .failure(.notAuthorized): denied = true
                default: break
                }
            }
            let best = tracks.first(where: \.isPlaying) ?? tracks.first
            Task { @MainActor in
                self?.apply(best, denied: denied)
            }
        }
    }

    func playPause() { send("playpause") }
    func nextTrack() { send("next track") }
    func previousTrack() { send("previous track") }

    func open(_ source: NowPlaying.Source) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func isInstalled(_ source: NowPlaying.Source) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundleID) != nil
    }

    // MARK: - Private

    private func send(_ command: String) {
        guard let source = nowPlaying?.source else { return }
        if command == "playpause" {
            nowPlaying?.isPlaying.toggle() // feels instant; the next poll corrects it if needed
        }
        guard !DemoMode.isOn else { return }
        queue.async { [weak self] in
            _ = MediaScripts.run("tell application \"\(source.rawValue)\" to \(command)")
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(250))
                self?.refresh()
            }
        }
    }

    private func apply(_ track: NowPlaying?, denied: Bool) {
        isAccessDenied = track == nil && denied
        if nowPlaying != track { nowPlaying = track }

        guard let track else {
            artwork = nil
            artworkTrackID = nil
            return
        }
        guard track.id != artworkTrackID else { return }
        artworkTrackID = track.id
        artwork = nil
        loadArtwork(for: track)
    }

    private func loadArtwork(for track: NowPlaying) {
        switch track.source {
        case .music:
            queue.async { [weak self] in
                let data = MediaScripts.musicArtworkData()
                Task { @MainActor in
                    guard let self, self.artworkTrackID == track.id else { return }
                    self.artwork = data.flatMap(NSImage.init(data:))
                }
            }
        case .spotify:
            queue.async { [weak self] in
                let url = MediaScripts.spotifyArtworkURL()
                Task { @MainActor in
                    guard let url, let (data, _) = try? await URLSession.shared.data(from: url) else { return }
                    guard let self, self.artworkTrackID == track.id else { return }
                    self.artwork = NSImage(data: data)
                }
            }
        }
    }
}

/// AppleScript snippets. Always called on `MediaController`'s serial queue.
enum MediaScripts {
    enum Failure: Error {
        case notAuthorized
        case failed
    }

    static func fetch(_ source: NowPlaying.Source) -> Result<NowPlaying?, Failure> {
        let app = source.rawValue
        let script = """
        if application "\(app)" is running then
            tell application "\(app)"
                set playerState to (player state as text)
                if playerState is "stopped" then return "stopped"
                set t to current track
                return playerState & linefeed & (name of t) & linefeed & (artist of t) & linefeed & (album of t) & linefeed & ((duration of t) as text) & linefeed & ((player position) as text)
            end tell
        end if
        return "stopped"
        """

        switch run(script) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let descriptor):
            let lines = (descriptor.stringValue ?? "").components(separatedBy: "\n")
            guard lines.count >= 6 else { return .success(nil) }
            var duration = number(lines[4])
            if source == .spotify { duration /= 1000 } // Spotify reports milliseconds
            return .success(NowPlaying(
                source: source,
                title: lines[1],
                artist: lines[2],
                album: lines[3],
                isPlaying: lines[0] == "playing",
                duration: duration,
                position: number(lines[5]),
                fetchedAt: Date()
            ))
        }
    }

    static func musicArtworkData() -> Data? {
        let script = """
        tell application "Music" to get raw data of artwork 1 of current track
        """
        guard case .success(let descriptor) = run(script) else { return nil }
        let data = descriptor.data
        return data.isEmpty ? nil : data
    }

    static func spotifyArtworkURL() -> URL? {
        guard case .success(let descriptor) = run("tell application \"Spotify\" to get artwork url of current track"),
              let string = descriptor.stringValue
        else { return nil }
        return URL(string: string)
    }

    @discardableResult
    static func run(_ source: String) -> Result<NSAppleEventDescriptor, Failure> {
        guard let script = NSAppleScript(source: source) else { return .failure(.failed) }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let code = error[NSAppleScript.errorNumber] as? Int
            return .failure(code == -1743 ? .notAuthorized : .failed)
        }
        return .success(result)
    }

    /// AppleScript formats reals with the user's decimal separator.
    private static func number(_ text: String) -> Double {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }
}
