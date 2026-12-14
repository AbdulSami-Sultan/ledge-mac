import SwiftUI

/// "Speed" tab: animated gauge, results with what the connection is good for, and connection details.
struct SpeedTestView: View {
    @ObservedObject var speed: SpeedTestStore

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            SpeedGauge(speed: speed)
                .frame(width: 150, height: 140)
            ResultsColumn(speed: speed)
                .frame(width: 214)
            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(width: 1, height: 120)
                .padding(.top, 8)
            ConnectionColumn(speed: speed)
                .frame(maxWidth: .infinity)
        }
        .onAppear { speed.refreshInfo() }
    }
}

// MARK: - Gauge

/// Gauge scale marks. The scale is stepped so both slow and gigabit connections move the needle.
private let gaugeMarks: [Double] = [0, 5, 10, 25, 50, 100, 250, 500, 1000]

/// Position of a speed on the gauge, 0...1.
private func gaugeFraction(_ mbps: Double) -> Double {
    guard mbps > 0 else { return 0 }
    for index in 1..<gaugeMarks.count where mbps <= gaugeMarks[index] {
        let low = gaugeMarks[index - 1], high = gaugeMarks[index]
        return (Double(index - 1) + (mbps - low) / (high - low)) / Double(gaugeMarks.count - 1)
    }
    return 1
}

private struct SpeedGauge: View {
    @ObservedObject var speed: SpeedTestStore

    /// The gauge is a 270° arc open at the bottom, starting at 135° (lower left).
    private let sweep = 0.75
    private let radius: CGFloat = 58

    private var phase: SpeedTestStore.Phase { speed.phase }
    private var isTransferring: Bool { phase == .download || phase == .upload }

    private var fraction: Double {
        switch phase {
        case .download, .upload, .done: gaugeFraction(speed.liveValue)
        case .ping: speed.phaseProgress * 0.12
        default: 0
        }
    }

    var body: some View {
        ZStack {
            Group {
                track
                ticks
                fill
                if phase == .connecting { ConnectingSweep(radius: radius, sweep: sweep) }
                if phase == .ping { PingRipples() }
                if phase.isRunning { needle }
                hub
            }
            .frame(width: radius * 2 + 16, height: radius * 2 + 16)
            .offset(y: -8)

            readout
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }

    private var track: some View {
        Circle()
            .trim(from: 0, to: sweep)
            .stroke(.white.opacity(0.1), style: StrokeStyle(lineWidth: 8, lineCap: .round))
            .frame(width: radius * 2, height: radius * 2)
            .rotationEffect(.degrees(135))
    }

    private var fill: some View {
        let gradient = AngularGradient(
            colors: [phase.tint.opacity(0.45), phase.tint, .white.opacity(0.9)],
            center: .center, startAngle: .degrees(0), endAngle: .degrees(270)
        )
        return ZStack {
            // Soft glow under the bright arc.
            Circle()
                .trim(from: 0, to: sweep * fraction)
                .stroke(phase.tint.opacity(0.6), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .blur(radius: 6)
            Circle()
                .trim(from: 0, to: sweep * fraction)
                .stroke(gradient, style: StrokeStyle(lineWidth: 8, lineCap: .round))
        }
        .frame(width: radius * 2, height: radius * 2)
        .rotationEffect(.degrees(135))
        .animation(.easeOut(duration: 0.35), value: fraction)
        .animation(.easeInOut(duration: 0.4), value: phase)
    }

    private var ticks: some View {
        ZStack {
            ForEach(Array(gaugeMarks.enumerated()), id: \.offset) { index, mark in
                let angle = Angle.degrees(135 + 270 * Double(index) / Double(gaugeMarks.count - 1))
                Capsule()
                    .fill(.white.opacity(0.35))
                    .frame(width: 1.5, height: 4)
                    .offset(y: -(radius - 12))
                    .rotationEffect(angle + .degrees(90))
                if index.isMultiple(of: 2) {
                    Text(mark >= 1000 ? "1G" : String(Int(mark)))
                        .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.45))
                        .offset(x: cos(angle.radians) * (radius - 22), y: sin(angle.radians) * (radius - 22))
                }
            }
        }
    }

    private var needle: some View {
        let angle = 135 + 270 * fraction
        return Capsule()
            .fill(LinearGradient(colors: [.white, phase.tint], startPoint: .top, endPoint: .bottom))
            .frame(width: 3, height: radius - 20)
            .shadow(color: phase.tint, radius: 4)
            .offset(y: -(radius - 20) / 2 - 6)
            .rotationEffect(.degrees(angle + 90))
            .animation(.interpolatingSpring(stiffness: 90, damping: 9), value: angle)
            .transition(.opacity.combined(with: .scale(scale: 0.4)))
    }

    @ViewBuilder
    private var hub: some View {
        if phase.isRunning {
            Circle()
                .fill(.white)
                .frame(width: 9, height: 9)
                .shadow(color: phase.tint, radius: 5)
                .transition(.scale)
        } else {
            GoButton(label: phase == .idle ? "GO" : "AGAIN", tint: .cyan) { speed.start() }
                .transition(.scale.combined(with: .opacity))
        }
    }

    private var readout: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(valueText)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: speed.liveValue))
                    .animation(.snappy(duration: 0.25), value: speed.liveValue)
                Text(phase == .ping ? "ms" : "Mbps")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.notchSecondary)
            }
            .opacity(showsValue ? 1 : 0)
            HStack(spacing: 3) {
                if let symbol = phaseSymbol {
                    Image(systemName: symbol).foregroundStyle(phase.tint)
                }
                Text(phaseLabel).lineLimit(1)
            }
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(isFailed ? .red : Color.notchSecondary)
        }
    }

    private var showsValue: Bool {
        switch phase {
        case .ping: speed.liveValue > 0
        case .download, .upload, .done: true
        default: false
        }
    }

    private var valueText: String {
        phase == .ping ? String(format: "%.0f", speed.liveValue) : formatSpeed(speed.liveValue)
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private var phaseSymbol: String? {
        switch phase {
        case .download: "arrow.down"
        case .upload: "arrow.up"
        case .ping: "dot.radiowaves.left.and.right"
        default: nil
        }
    }

    private var phaseLabel: String {
        switch phase {
        case .idle: "Tap GO to test"
        case .connecting: "Finding server…"
        case .ping: "Measuring ping"
        case .download: "Download"
        case .upload: "Upload"
        case .done: "Download speed"
        case .failed(let reason): reason
        }
    }
}

/// Round start button with a breathing glow and an expanding ring.
private struct GoButton: View {
    let label: String
    let tint: Color
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                let wave = time.truncatingRemainder(dividingBy: 1.8) / 1.8 // 0...1 every 1.8 s
                let breathe = (sin(time * 2.6) + 1) / 2

                ZStack {
                    Circle()
                        .stroke(tint.opacity(0.7 * (1 - wave)), lineWidth: 1.5)
                        .frame(width: 50, height: 50)
                        .scaleEffect(1 + wave * 0.35)
                    Circle()
                        .fill(RadialGradient(colors: [tint.opacity(0.95), .blue.opacity(0.85)], center: .topLeading, startRadius: 2, endRadius: 50))
                        .frame(width: 50, height: 50)
                        .shadow(color: tint.opacity(0.35 + 0.35 * breathe), radius: 6 + 6 * breathe)
                    Text(label)
                        .font(.system(size: label.count > 2 ? 10 : 15, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                }
                .scaleEffect(isHovering ? 1.08 : 1)
            }
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { isHovering = hovering }
        }
        .help("Start speed test")
    }
}

/// Echo-like rings from the hub while ping is being measured.
private struct PingRipples: View {
    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3, id: \.self) { index in
                    let progress = (time / 1.2 + Double(index) / 3).truncatingRemainder(dividingBy: 1)
                    Circle()
                        .stroke(Color.yellow.opacity(0.6 * (1 - progress)), lineWidth: 1.5)
                        .frame(width: 10 + 80 * progress, height: 10 + 80 * progress)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// A bright segment chasing around the track while the test connects.
private struct ConnectingSweep: View {
    let radius: CGFloat
    let sweep: Double

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let head = (time / 1.1).truncatingRemainder(dividingBy: 1) * sweep
            Circle()
                .trim(from: max(0, head - 0.12), to: head)
                .stroke(Color.yellow, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .frame(width: radius * 2, height: radius * 2)
                .rotationEffect(.degrees(135))
                .shadow(color: .yellow, radius: 5)
        }
    }
}

// MARK: - Results

private struct ResultsColumn: View {
    @ObservedObject var speed: SpeedTestStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Speed test")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.notchSecondary)
                Spacer()
                if speed.isRunning {
                    Button("Stop") { speed.cancel() }
                        .buttonStyle(MiniCapsuleButtonStyle())
                } else if let result = speed.lastResult {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        HStack(spacing: 4) {
                            Text(result.date, format: .relative(presentation: .named))
                            if let used = result.dataUsed {
                                Text("· \(formatBytes(used))")
                                    .help("Data used by the last test")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(Color.notchSecondary)
                    }
                } else if speed.local.isExpensive || speed.local.kind == .cellular {
                    Label("Uses mobile data", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .help("A test can use tens of megabytes or more on a fast connection")
                }
            }
            .frame(height: 18)

            MetricRow(symbol: "arrow.down.circle.fill", title: "Download", tint: .cyan,
                      value: speed.downloadMbps.map(formatSpeed), unit: "Mbps",
                      isActive: speed.phase == .download, progress: speed.phaseProgress,
                      samples: speed.phase == .download ? speed.samples : [])
            MetricRow(symbol: "arrow.up.circle.fill", title: "Upload", tint: .purple,
                      value: speed.uploadMbps.map(formatSpeed), unit: "Mbps",
                      isActive: speed.phase == .upload, progress: speed.phaseProgress,
                      samples: speed.phase == .upload ? speed.samples : [])
            LatencyRow(ping: speed.pingMs, jitter: speed.jitterMs,
                       isActive: speed.phase == .ping, progress: speed.phaseProgress)

            if speed.phase == .done, let result = speed.lastResult {
                HStack(spacing: 4) {
                    ForEach(SpeedVerdict.all(for: result)) { verdict in
                        VerdictChip(verdict: verdict)
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: speed.phase)
    }
}

private struct MetricRow: View {
    let symbol: String
    let title: String
    let tint: Color
    let value: String?
    let unit: String
    let isActive: Bool
    let progress: Double
    let samples: [Double]

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(tint)
                .symbolEffect(.pulse, isActive: isActive)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.notchSecondary)
                .lineLimit(1)
            Spacer(minLength: 2)
            if let value {
                Text(value)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(unit)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Color.notchSecondary)
            } else {
                Text("–").foregroundStyle(Color.notchSecondary)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 7).fill(.white.opacity(isActive ? 0.12 : 0.06))
                if isActive {
                    // Live trace of this phase's speed behind the row.
                    TraceShape(values: samples)
                        .fill(LinearGradient(colors: [tint.opacity(0.35), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                    GeometryReader { proxy in
                        Capsule()
                            .fill(tint)
                            .frame(width: proxy.size.width * progress, height: 2)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .padding(.horizontal, 4)
                    .animation(.linear(duration: 0.2), value: progress)
                }
            }
        }
        .animation(.snappy(duration: 0.25), value: value)
    }
}

/// Ping and jitter share a row: both are small numbers in milliseconds.
private struct LatencyRow: View {
    let ping: Double?
    let jitter: Double?
    let isActive: Bool
    let progress: Double

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "timer")
                .font(.system(size: 11))
                .foregroundStyle(.yellow)
                .symbolEffect(.pulse, isActive: isActive)
            item("Ping", ping)
            Spacer(minLength: 4)
            Image(systemName: "waveform.path")
                .font(.system(size: 10))
                .foregroundStyle(.yellow.opacity(0.8))
            item("Jitter", jitter)
        }
        .padding(.horizontal, 7)
        .frame(height: 22)
        .background {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 7).fill(.white.opacity(isActive ? 0.12 : 0.06))
                if isActive {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(.yellow)
                            .frame(width: proxy.size.width * min(progress, 1), height: 2)
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .padding(.horizontal, 4)
                    .animation(.linear(duration: 0.2), value: progress)
                }
            }
        }
        .animation(.snappy(duration: 0.25), value: ping)
    }

    private func item(_ title: String, _ value: Double?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.notchSecondary)
            Text(value.map { String(format: "%.0f", $0) } ?? "–")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            if value != nil {
                Text("ms")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Color.notchSecondary)
            }
        }
        .fixedSize()
    }
}

/// Filled area chart, scaled to its own maximum.
private struct TraceShape: Shape {
    var values: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard values.count > 1, let high = values.max(), high > 0 else { return path }
        let step = rect.width / Double(max(values.count - 1, 1))
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for (index, value) in values.enumerated() {
            path.addLine(to: CGPoint(x: rect.minX + step * Double(index), y: rect.maxY - rect.height * 0.85 * value / high))
        }
        path.addLine(to: CGPoint(x: rect.minX + step * Double(values.count - 1), y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct VerdictChip: View {
    let verdict: SpeedVerdict

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: verdict.isGood ? "checkmark.circle.fill" : "xmark.circle")
                .foregroundStyle(verdict.isGood ? .green : Color.notchSecondary)
            Text(verdict.title)
                .lineLimit(1)
        }
        .font(.system(size: 9, weight: .semibold))
        .foregroundStyle(verdict.isGood ? .white : Color.notchSecondary)
        .padding(.horizontal, 6)
        .frame(height: 18)
        .background(Capsule().fill(.white.opacity(verdict.isGood ? 0.1 : 0.05)))
        .help(verdict.isGood ? "Fast enough for \(verdict.title.lowercased())" : "May struggle with \(verdict.title.lowercased())")
    }
}

// MARK: - Connection details

private struct ConnectionColumn: View {
    @ObservedObject var speed: SpeedTestStore

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: speed.local.kind.symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(connectionTitle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                if speed.local.kind == .wifi {
                    SignalBars(bars: speed.local.signalBars)
                }
                Spacer()
                if speed.isLoadingPublicInfo {
                    ProgressView().controlSize(.mini)
                }
            }
            .frame(height: 18)

            InfoRow(title: "Public IP") {
                HStack(spacing: 4) {
                    Text(speed.publicInfo?.ip.map { speed.hidesIP ? masked($0) : $0 } ?? "–")
                        .textSelection(.enabled)
                    if speed.publicInfo?.ip != nil {
                        Button { speed.hidesIP.toggle() } label: {
                            Image(systemName: speed.hidesIP ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.notchSecondary)
                        .help(speed.hidesIP ? "Show IP address" : "Hide IP address")
                    }
                }
            }
            InfoRow(title: "Provider") { Text(speed.publicInfo?.isp ?? "–") }
            InfoRow(title: "Location") { Text(speed.hidesIP ? "Hidden" : (speed.publicInfo?.location ?? "–")) }
            InfoRow(title: "Local IP") { Text(speed.local.localIP ?? "–").textSelection(.enabled) }
            if speed.local.kind == .wifi {
                InfoRow(title: "Signal") { Text(signalText) }
                InfoRow(title: "Link rate") { Text(linkText) }
            } else {
                InfoRow(title: "Interface") { Text(speed.local.interfaceName ?? "–") }
            }
            InfoRow(title: "Test server") { Text(speed.publicInfo?.server.map { "Cloudflare · \($0)" } ?? "Cloudflare") }
        }
    }

    private var connectionTitle: String {
        var parts = [speed.local.kind.rawValue]
        if let band = speed.local.band { parts.append(band) }
        if speed.local.isExpensive { parts.append("Hotspot") }
        return parts.joined(separator: " · ")
    }

    private var signalText: String {
        guard let quality = speed.local.signalQuality, let rssi = speed.local.rssi else { return "–" }
        return "\(quality) · \(rssi) dBm"
    }

    private var linkText: String {
        var parts: [String] = []
        if let rate = speed.local.linkRateMbps { parts.append("\(Int(rate)) Mbps") }
        if let channel = speed.local.channel { parts.append("ch \(channel)") }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    /// Keeps the first part visible so you can tell addresses apart: "84.•••.•••.•••".
    private func masked(_ ip: String) -> String {
        if ip.contains(":") { return (ip.split(separator: ":").first.map(String.init) ?? "") + ":••••:••••" }
        let parts = ip.split(separator: ".")
        return parts.enumerated().map { $0.offset == 0 ? String($0.element) : "•••" }.joined(separator: ".")
    }
}

private struct InfoRow<Value: View>: View {
    let title: String
    @ViewBuilder let value: () -> Value

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .foregroundStyle(Color.notchSecondary)
                .frame(width: 62, alignment: .leading)
            value()
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 10.5, weight: .medium))
        .frame(height: 14)
    }
}

private struct SignalBars: View {
    let bars: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(1...4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(index <= bars ? Color.green : .white.opacity(0.2))
                    .frame(width: 3, height: 3 + CGFloat(index) * 2)
            }
        }
    }
}

private struct MiniCapsuleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 8)
            .frame(height: 18)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.1 : 0.18)))
            .foregroundStyle(.white)
    }
}
