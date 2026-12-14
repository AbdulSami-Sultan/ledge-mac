import Combine
import Foundation
import Network
import SwiftUI
import os

/// Runs speed tests and keeps connection details for the Speed tab and the closed-notch live view.
@MainActor
final class SpeedTestStore: ObservableObject {
    enum Phase: Equatable {
        case idle, connecting, ping, download, upload, done
        case failed(String)

        var isRunning: Bool {
            switch self {
            case .connecting, .ping, .download, .upload: true
            default: false
            }
        }

        var title: String {
            switch self {
            case .idle: "Ready"
            case .connecting: "Connecting"
            case .ping: "Ping"
            case .download: "Download"
            case .upload: "Upload"
            case .done: "Done"
            case .failed: "Failed"
            }
        }

        var tint: Color {
            switch self {
            case .ping, .connecting: .yellow
            case .upload: .purple
            default: .cyan
            }
        }
    }

    struct Result: Codable, Equatable {
        var pingMs: Double
        var jitterMs: Double
        var downloadMbps: Double
        var uploadMbps: Double
        var date: Date
        /// Download plus upload bytes (nil for results saved by older versions).
        var dataUsed: Int64?
    }

    @Published private(set) var phase: Phase = .idle
    /// Live value for the gauge: Mbps while transferring, ms during ping.
    @Published private(set) var liveValue: Double = 0
    /// How far the current phase is, 0...1.
    @Published private(set) var phaseProgress: Double = 0
    @Published private(set) var pingMs: Double?
    @Published private(set) var jitterMs: Double?
    @Published private(set) var downloadMbps: Double?
    @Published private(set) var uploadMbps: Double?
    /// Speed samples of the current transfer phase, for the trace under the gauge.
    @Published private(set) var samples: [Double] = []
    @Published private(set) var lastResult: Result?

    @Published private(set) var local = LocalConnection()
    @Published private(set) var publicInfo: PublicConnection?
    @Published private(set) var isLoadingPublicInfo = false
    @Published var hidesIP: Bool {
        didSet { UserDefaults.standard.set(hidesIP, forKey: "SpeedHidesIP") }
    }

    /// Called with the result when a test completes.
    var onFinish: ((Result) -> Void)?

    private static let log = Logger(subsystem: "io.github.abdulsami-sultan.Ledge", category: "SpeedTest")
    /// Set once the Speed tab is opened or a test runs; public details are only looked up after that.
    private var wantsPublicInfo = false
    private var testTask: Task<Void, Never>?
    private var pingCount = 0
    private var publicInfoFetched: Date?
    private let monitor = NWPathMonitor()
    private var latestPath: NWPath?
    private let resultKey = "SpeedTestLastResult"

    init() {
        hidesIP = UserDefaults.standard.bool(forKey: "SpeedHidesIP")
        if let data = UserDefaults.standard.data(forKey: resultKey) {
            lastResult = try? JSONDecoder().decode(Result.self, from: data)
        }
        if let lastResult { show(lastResult) }

        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                let changed = self.latestPath.map { $0.availableInterfaces.first?.name != path.availableInterfaces.first?.name } ?? false
                self.latestPath = path
                self.refreshLocal()
                // A different network means a different public address.
                if changed { self.publicInfoFetched = nil; self.publicInfo = nil }
                // Look up (again) once the network is known, if the tab already asked for it.
                if self.wantsPublicInfo, self.publicInfo == nil, path.status == .satisfied { self.loadPublicInfo() }
            }
        }
        monitor.start(queue: .main)
    }

    var isRunning: Bool { phase.isRunning }

    /// Refreshes Wi-Fi details and, at most every five minutes, the public IP lookup.
    func refreshInfo() {
        wantsPublicInfo = true
        refreshLocal()
        if let publicInfoFetched, Date().timeIntervalSince(publicInfoFetched) < 300, publicInfo != nil { return }
        loadPublicInfo()
    }

    func refreshLocal() {
        guard let latestPath else { return }
        local = NetworkInfo.local(path: latestPath)
    }

    private func loadPublicInfo() {
        guard !isLoadingPublicInfo, local.kind != .offline else { return }
        isLoadingPublicInfo = true
        Task {
            let info = await NetworkInfo.publicConnection()
            publicInfo = info.ip == nil ? nil : info
            publicInfoFetched = Date()
            isLoadingPublicInfo = false
        }
    }

    func toggle() {
        isRunning ? cancel() : start()
    }

    func start() {
        guard !isRunning else { return }
        testTask?.cancel()
        pingMs = nil; jitterMs = nil; downloadMbps = nil; uploadMbps = nil
        samples = []
        liveValue = 0
        phaseProgress = 0
        withAnimation(.snappy) { phase = .connecting }
        refreshInfo()

        testTask = Task { [weak self] in
            await self?.run()
        }
    }

    func cancel() {
        testTask?.cancel()
        testTask = nil
        withAnimation(.snappy) {
            liveValue = 0
            phase = lastResult == nil ? .idle : .done
        }
        if let lastResult { show(lastResult) }
    }

    private func run() async {
        do {
            // Ping
            withAnimation(.snappy) { phase = .ping }
            pingCount = 0
            let latency = try await SpeedTestEngine.measureLatency { [weak self] ms in
                Task { @MainActor in
                    guard let self, self.phase == .ping else { return }
                    self.pingCount += 1
                    self.liveValue = ms
                    self.phaseProgress = Double(self.pingCount) / 12
                }
            }
            pingMs = latency.pingMs
            jitterMs = latency.jitterMs

            // Download
            try Task.checkCancellation()
            beginTransfer(.download)
            let download = try await SpeedTestEngine.measureThroughput(.download, duration: 10) { [weak self] mbps, progress in
                self?.sample(mbps, progress: progress)
            }
            downloadMbps = download.mbps

            // Upload
            try Task.checkCancellation()
            beginTransfer(.upload)
            let upload = try await SpeedTestEngine.measureThroughput(.upload, duration: 10) { [weak self] mbps, progress in
                self?.sample(mbps, progress: progress)
            }
            uploadMbps = upload.mbps

            let result = Result(pingMs: latency.pingMs, jitterMs: latency.jitterMs,
                                downloadMbps: download.mbps, uploadMbps: upload.mbps, date: Date(),
                                dataUsed: download.dataUsed + upload.dataUsed)
            lastResult = result
            if let data = try? JSONEncoder().encode(result) {
                UserDefaults.standard.set(data, forKey: resultKey)
            }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                liveValue = result.downloadMbps
                phase = .done
            }
            refreshLocal()
            if publicInfo == nil { loadPublicInfo() }
            Self.log.notice("Result: ping \(result.pingMs, format: .fixed(precision: 1)) ms, jitter \(result.jitterMs, format: .fixed(precision: 1)) ms, down \(result.downloadMbps, format: .fixed(precision: 1)) Mbps, up \(result.uploadMbps, format: .fixed(precision: 1)) Mbps, data \(result.dataUsed ?? 0) bytes")
            onFinish?(result)
        } catch is CancellationError {
            // cancel() already reset the state.
        } catch let error as URLError where error.code == .cancelled {
            // Same: the session was torn down on cancel.
        } catch {
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) {
                liveValue = 0
                phase = .failed(Self.describe(error))
            }
        }
    }

    private func beginTransfer(_ next: Phase) {
        samples = []
        phaseProgress = 0
        withAnimation(.snappy) {
            liveValue = 0
            phase = next
        }
    }

    private func sample(_ mbps: Double, progress: Double) {
        guard phase == .download || phase == .upload else { return }
        liveValue = mbps
        phaseProgress = progress
        samples.append(mbps)
        if phase == .download { downloadMbps = mbps } else { uploadMbps = mbps }
    }

    private func show(_ result: Result) {
        pingMs = result.pingMs
        jitterMs = result.jitterMs
        downloadMbps = result.downloadMbps
        uploadMbps = result.uploadMbps
        liveValue = result.downloadMbps
        phase = .done
    }

    private static func describe(_ error: Error) -> String {
        guard let error = error as? URLError else { return "The test couldn't finish" }
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost: return "No internet connection"
        case .timedOut: return "The test server didn't respond"
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "Couldn't reach the test server"
        default: return "The test couldn't finish"
        }
    }
}

/// What a connection is good for, from a finished test.
struct SpeedVerdict: Identifiable {
    let title: String
    let symbol: String
    let isGood: Bool
    var id: String { title }

    static func all(for result: SpeedTestStore.Result) -> [SpeedVerdict] {
        [
            SpeedVerdict(title: "4K video", symbol: "play.tv.fill", isGood: result.downloadMbps >= 25),
            SpeedVerdict(title: "Video calls", symbol: "video.fill",
                         isGood: result.downloadMbps >= 4 && result.uploadMbps >= 3 && result.pingMs < 100),
            SpeedVerdict(title: "Gaming", symbol: "gamecontroller.fill",
                         isGood: result.pingMs < 50 && result.jitterMs < 15 && result.downloadMbps >= 5),
        ]
    }
}

/// "245", "9.8", "1.2 G" style numbers for Mbps.
func formatSpeed(_ mbps: Double) -> String {
    switch mbps {
    case ..<10: String(format: "%.1f", mbps)
    case ..<1000: String(format: "%.0f", mbps)
    default: String(format: "%.2f G", mbps / 1000)
    }
}
