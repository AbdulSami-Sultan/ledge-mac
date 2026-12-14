import Foundation
import os

/// Measures latency and throughput against Cloudflare's public speed test endpoints
/// (speed.cloudflare.com), the same servers its web speed test uses.
enum SpeedTestEngine {
    static let base = URL(string: "https://speed.cloudflare.com")!

    struct Latency: Sendable {
        let pingMs: Double
        let jitterMs: Double
    }

    /// Sends small requests one after another and times the server's reply
    /// (request sent → first byte back), ignoring connection setup.
    static func measureLatency(samples: Int = 12, onSample: @escaping @Sendable (Double) -> Void) async throws -> Latency {
        let session = URLSession(configuration: .speedTest(streams: 1))
        defer { session.invalidateAndCancel() }
        var times: [Double] = []
        for index in 0..<samples + 1 {
            try Task.checkCancellation()
            var request = URLRequest(url: base.appendingPathComponent("__down").appending(queryItems: [.init(name: "bytes", value: "0")]))
            request.timeoutInterval = 5
            let recorder = MetricsRecorder()
            let (_, response) = try await session.data(for: request, delegate: recorder)
            guard index > 0, let rtt = recorder.roundTrip(response: response) else { continue } // first one warms up the connection
            times.append(rtt)
            onSample(rtt)
        }
        guard !times.isEmpty else { throw URLError(.cannotConnectToHost) }
        let sorted = times.sorted()
        let ping = sorted[sorted.count / 2]
        let jitter = zip(times, times.dropFirst()).map { abs($0 - $1) }.reduce(0, +) / Double(max(times.count - 1, 1))
        return Latency(pingMs: ping, jitterMs: jitter)
    }

    enum Direction: Sendable {
        case download, upload
    }

    /// Transfers data on several parallel streams for `duration` seconds and reports the
    /// current speed (Mbps over the last second) about five times a second. The result
    /// ignores the first `warmUp` seconds while TCP ramps up.
    static func measureThroughput(
        _ direction: Direction,
        duration: Double,
        warmUp: Double = 1.5,
        streams: Int = 6,
        onSample: @escaping @MainActor (_ mbps: Double, _ progress: Double) -> Void
    ) async throws -> Throughput {
        let probe = ThroughputProbe(direction: direction, streams: streams)
        probe.start()
        defer { probe.stop() }

        let start = ContinuousClock.now
        var history: [(time: Double, bytes: Int64)] = [(0, 0)]
        var warmUpBytes: Int64?
        while true {
            try await Task.sleep(for: .milliseconds(200))
            let elapsed = (ContinuousClock.now - start).seconds
            let bytes = probe.bytes
            history.append((elapsed, bytes))
            if warmUpBytes == nil, elapsed >= warmUp { warmUpBytes = bytes }

            if probe.hasGivenUp, bytes == 0 { throw probe.failure ?? URLError(.cannotConnectToHost) }
            let window = history.last(where: { $0.time <= elapsed - 1 }) ?? history[0]
            let current = mbps(bytes - window.bytes, over: elapsed - window.time)
            await onSample(current, min(elapsed / duration, 1))

            if elapsed >= duration {
                let measured = bytes - (warmUpBytes ?? 0)
                let span = elapsed - (warmUpBytes == nil ? 0 : warmUp)
                return Throughput(mbps: mbps(measured, over: span), dataUsed: probe.dataUsed)
            }
        }
    }

    struct Throughput: Sendable {
        let mbps: Double
        /// Bytes that actually went over the network, including warm-up.
        let dataUsed: Int64
    }

    static func mbps(_ bytes: Int64, over seconds: Double) -> Double {
        guard seconds > 0 else { return 0 }
        return Double(bytes) * 8 / seconds / 1_000_000
    }
}

extension Duration {
    var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

extension URLSessionConfiguration {
    static func speedTest(streams: Int) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.httpMaximumConnectionsPerHost = max(streams, 1)
        configuration.timeoutIntervalForRequest = 15
        return configuration
    }
}

/// Times one request: from the request being sent to the first byte of the reply,
/// minus the server's own processing time when it reports it (`Server-Timing`).
private final class MetricsRecorder: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let metrics = OSAllocatedUnfairLock<URLSessionTaskMetrics?>(initialState: nil)

    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        self.metrics.withLock { $0 = metrics }
    }

    func roundTrip(response: URLResponse) -> Double? {
        guard let transaction = metrics.withLock({ $0 })?.transactionMetrics.last,
              let sent = transaction.requestStartDate,
              let firstByte = transaction.responseStartDate
        else { return nil }
        var milliseconds = firstByte.timeIntervalSince(sent) * 1000
        if let timing = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Server-Timing"),
           let range = timing.range(of: "dur="),
           let serverTime = Double(timing[range.upperBound...].prefix { "0123456789.".contains($0) }) {
            milliseconds -= serverTime
        }
        return max(milliseconds, 0.1)
    }
}

/// Keeps `streams` downloads or uploads going back to back and counts the bytes moved.
///
/// Downloads count bytes as they arrive. Uploads count a request's bytes only once the server
/// has answered it: macOS reports upload bytes as "sent" when they're buffered, which can run
/// far ahead of the network on slow links. Upload sizes adapt so each request takes about a
/// second, keeping the live reading smooth on both slow and fast connections.
private final class ThroughputProbe: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private struct State {
        var bytes: Int64 = 0
        /// Upload bytes handed to the network, confirmed or not (for data usage).
        var sent: Int64 = 0
        var stopped = false
        var errors = 0
        var completed = 0
        var rejected = 0
        var activeStreams = 0
        var uploadSize = ThroughputProbe.initialUploadSize
        /// Start time and size of each upload in flight, by task identifier.
        var uploads: [Int: (start: ContinuousClock.Instant, size: Int)] = [:]
        var failure: Error?
    }

    private static let log = Logger(subsystem: "io.github.abdulsami-sultan.Ledge", category: "SpeedTest")
    private static let initialUploadSize = 32_000
    private static let uploadSizes = 16_000...16_000_000
    /// Upload bodies are slices of this.
    private static let uploadData = Data(count: uploadSizes.upperBound)

    private let direction: SpeedTestEngine.Direction
    private let streams: Int
    private let state = OSAllocatedUnfairLock(initialState: State())
    private var session: URLSession!

    init(direction: SpeedTestEngine.Direction, streams: Int) {
        self.direction = direction
        self.streams = streams
        super.init()
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: .speedTest(streams: streams), delegate: self, delegateQueue: queue)
    }

    var bytes: Int64 { state.withLock { $0.bytes } }
    var dataUsed: Int64 { state.withLock { direction == .download ? $0.bytes : $0.sent } }
    var failure: Error? { state.withLock { $0.failure } }
    /// Every stream failed repeatedly and stopped.
    var hasGivenUp: Bool { state.withLock { $0.activeStreams == 0 && !$0.stopped } }

    func start() {
        state.withLock { $0.activeStreams = streams }
        for _ in 0..<streams { launch() }
    }

    func stop() {
        let summary = state.withLock { state -> State in
            state.stopped = true
            return state
        }
        session.invalidateAndCancel()
        Self.log.notice("\(self.direction == .download ? "Download" : "Upload", privacy: .public): \(summary.completed) requests completed, \(summary.rejected) rejected, \(summary.errors) failed, \(summary.bytes) bytes, last upload size \(summary.uploadSize)")
    }

    private func launch() {
        guard !state.withLock({ $0.stopped }) else { return }
        switch direction {
        case .download:
            let url = SpeedTestEngine.base.appendingPathComponent("__down")
                .appending(queryItems: [.init(name: "bytes", value: "50000000")])
            session.dataTask(with: URLRequest(url: url)).resume()
        case .upload:
            var request = URLRequest(url: SpeedTestEngine.base.appendingPathComponent("__up"))
            request.httpMethod = "POST"
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let size = state.withLock { $0.uploadSize }
            let task = session.uploadTask(with: request, from: Self.uploadData.prefix(size))
            state.withLock { $0.uploads[task.taskIdentifier] = (ContinuousClock.now, size) }
            task.resume()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard direction == .download else { return }
        state.withLock { $0.bytes += Int64(data.count) }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64, totalBytesExpectedToSend: Int64
    ) {
        state.withLock { $0.sent += bytesSent }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let keepGoing = state.withLock { state -> Bool in
            let upload = state.uploads.removeValue(forKey: task.taskIdentifier)
            guard !state.stopped else { return false }
            let status = (task.response as? HTTPURLResponse)?.statusCode
            if let error {
                state.errors += 1
                state.failure = error
            } else if let status, status != 200 {
                state.rejected += 1
                state.errors += 1
                state.failure = URLError(.badServerResponse)
            } else {
                state.completed += 1
                if let upload {
                    state.bytes += Int64(upload.size)
                    // Aim for requests of about a second.
                    let seconds = (ContinuousClock.now - upload.start).seconds
                    if seconds < 0.5 {
                        state.uploadSize = min(state.uploadSize * 2, Self.uploadSizes.upperBound)
                    } else if seconds > 2 {
                        state.uploadSize = max(state.uploadSize / 2, Self.uploadSizes.lowerBound)
                    }
                }
            }
            // Retire a stream that keeps failing.
            if state.errors >= 8 * streams || (error != nil && state.errors > 4 * streams) {
                state.activeStreams -= 1
                return false
            }
            return true
        }
        if keepGoing { launch() }
    }
}
