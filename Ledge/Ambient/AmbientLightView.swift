import AppKit
import QuartzCore
import SwiftUI

/// Light spilling out from behind the closed notch. Sits behind the black shape, so only
/// what falls outside it is visible.
struct AmbientLightLayer: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var ambient: AmbientStore
    let notch: CGSize

    /// Room around the notch for the light to fade out in.
    private static let spread = CGSize(width: 48, height: 30)

    private var scene: AmbientScene? {
        if model.isExpanded { return nil }
        return ambient.preview ?? (model.isIdle ? ambient.scene : nil)
    }

    var body: some View {
        ZStack(alignment: .top) {
            if let scene {
                AmbientLight(scene: scene, spread: Self.spread, brightness: ambient.brightness, isAnimated: ambient.isAnimated)
                    .frame(width: notch.width + Self.spread.width * 2, height: notch.height + Self.spread.height)
                    .id(scene)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The light can stay on all day, so it's built from Core Animation layers: the system
/// animates them on its own and Ledge does no work per frame.
private struct AmbientLight: NSViewRepresentable {
    let scene: AmbientScene
    let spread: CGSize
    let brightness: Double
    let isAnimated: Bool

    func makeNSView(context: Context) -> AmbientLightNSView {
        AmbientLightNSView(scene: scene, spread: spread)
    }

    func updateNSView(_ view: AmbientLightNSView, context: Context) {
        view.update(brightness: brightness, isAnimated: isAnimated)
    }
}

private final class AmbientLightNSView: NSView {
    private let scene: AmbientScene
    private let spread: CGSize
    private let colors: [CGColor]
    private var brightness = 0.0
    private var isAnimated = false

    /// Everything, dimmed by the brightness setting.
    private let content = CALayer()
    /// Scene colours, visible only where the blurred outline in its mask is.
    private let backlight = CAGradientLayer()
    private let halo = CAShapeLayer()
    private let rim = CAShapeLayer()
    private let wire = CAShapeLayer()
    private var bulbs: [CAShapeLayer] = []
    private var sparks: [CAShapeLayer] = []

    private static let bulbLoops = 4, bulbsPerLoop = 3
    /// Outlines are drawn this far off to the side so that only their shadow (the blur) shows.
    private static let offstage: CGFloat = 4000

    init(scene: AmbientScene, spread: CGSize) {
        self.scene = scene
        self.spread = spread
        colors = scene.colors.map { NSColor($0).cgColor }
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(content)

        backlight.colors = colors
        backlight.startPoint = CGPoint(x: 0, y: 0.5)
        backlight.endPoint = CGPoint(x: 1, y: 0.5)
        let mask = CALayer()
        for (outline, width, blur, opacity) in [(halo, 12.0, 8.0, 0.85), (rim, 3.0, 1.5, 1.0)] {
            outline.fillColor = nil
            outline.strokeColor = .black
            outline.lineWidth = width
            outline.shadowColor = .black
            outline.shadowRadius = blur
            outline.shadowOpacity = Float(opacity)
            outline.shadowOffset = CGSize(width: Self.offstage, height: 0)
            mask.addSublayer(outline)
        }
        backlight.mask = mask
        content.addSublayer(backlight)

        switch scene.style {
        case .glow: break
        case .bulbs: addBulbs()
        case .sparkles: addSparks()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(brightness: Double, isAnimated: Bool) {
        let motionChanged = isAnimated != self.isAnimated
        self.brightness = brightness
        self.isAnimated = isAnimated
        withoutImplicitAnimation { content.opacity = Float(brightness * scene.strength) }
        if motionChanged { needsLayout = true }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    /// Follows the notch as it swells or shrinks. Animations are timed from a fixed moment, so
    /// putting them back here doesn't restart them.
    override func layout() {
        super.layout()
        let notch = CGRect(x: spread.width, y: 0, width: bounds.width - spread.width * 2, height: bounds.height - spread.height)
        guard notch.width > 0, notch.height > 0 else { return }
        withoutImplicitAnimation {
            let scale = window?.backingScaleFactor ?? 2
            for layer in [content, backlight, halo, rim, wire] + bulbs + sparks { layer.contentsScale = scale }
            content.frame = bounds
            layoutBacklight(notch)
            layoutBulbs(notch)
            layoutSparks(notch)
        }
    }

    // MARK: - Backlight

    private func layoutBacklight(_ notch: CGRect) {
        backlight.frame = bounds
        backlight.mask?.frame = bounds
        let outline = NotchShape(topRadius: 6, bottomRadius: 10).path(in: notch)
            .offsetBy(dx: -Self.offstage, dy: 0).cgPath
        halo.path = outline
        rim.path = outline

        backlight.opacity = 0.8
        let breath = CABasicAnimation(keyPath: "opacity")
        breath.fromValue = 0.55
        breath.toValue = 1
        breath.duration = scene.breath / 2
        breath.autoreverses = true
        breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animate(backlight, with: breath)
    }

    // MARK: - Bulbs

    /// Fairy lights: a wire in shallow loops under the notch with bulbs that take turns glowing.
    private func addBulbs() {
        wire.fillColor = nil
        wire.strokeColor = CGColor(gray: 0.12, alpha: 0.9)
        wire.lineWidth = 1
        content.addSublayer(wire)
        for index in 0..<(Self.bulbLoops * Self.bulbsPerLoop) {
            let color = colors[index % colors.count]
            let bulb = CAShapeLayer()
            bulb.path = CGPath(ellipseIn: CGRect(x: -2.1, y: 0.5, width: 4.2, height: 6), transform: nil)
            bulb.fillColor = color
            bulb.shadowColor = color
            bulb.shadowOpacity = 1
            bulb.shadowRadius = 4
            bulb.shadowOffset = .zero
            content.addSublayer(bulb)
            bulbs.append(bulb)
        }
    }

    private func layoutBulbs(_ notch: CGRect) {
        guard !bulbs.isEmpty else { return }
        let left = notch.minX + 8, sag: CGFloat = 5
        let loopWidth = (notch.width - 16) / CGFloat(Self.bulbLoops)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: left, y: notch.maxY))
        for loop in 0..<Self.bulbLoops {
            let start = left + loopWidth * CGFloat(loop)
            path.addQuadCurve(to: CGPoint(x: start + loopWidth, y: notch.maxY),
                              control: CGPoint(x: start + loopWidth / 2, y: notch.maxY + sag * 2))
        }
        wire.path = path

        for (index, bulb) in bulbs.enumerated() {
            let t = (CGFloat(index % Self.bulbsPerLoop) + 0.5) / CGFloat(Self.bulbsPerLoop)
            bulb.position = CGPoint(x: left + loopWidth * (CGFloat(index / Self.bulbsPerLoop) + t),
                                    y: notch.maxY + sag * 4 * t * (1 - t)) // on the wire
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 0.55
            twinkle.toValue = 1
            twinkle.duration = 2
            twinkle.autoreverses = true
            twinkle.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Each colour is a quarter of a cycle behind the last.
            animate(bulb, with: twinkle, offset: Double(index % colors.count))
        }
    }

    // MARK: - Sparkles

    /// Four-pointed stars that fade in, drift down a little and fade out, each on its own cycle.
    private func addSparks() {
        for index in 0..<16 {
            let radius = 0.9 + 1.3 * Self.noise(index, 5)
            let star = CGMutablePath()
            for point in 0..<8 {
                let angle = Double(point) * .pi / 4
                let reach = point.isMultiple(of: 2) ? radius * 1.9 : radius * 0.6
                let position = CGPoint(x: cos(angle) * reach, y: sin(angle) * reach)
                if point == 0 { star.move(to: position) } else { star.addLine(to: position) }
            }
            star.closeSubpath()
            let color = colors[index % colors.count]
            let spark = CAShapeLayer()
            spark.path = star
            spark.fillColor = color
            spark.shadowColor = color
            spark.shadowOpacity = 1
            spark.shadowRadius = 2.5
            spark.shadowOffset = .zero
            content.addSublayer(spark)
            sparks.append(spark)
        }
    }

    private func layoutSparks(_ notch: CGRect) {
        let cycles = 6
        for (index, spark) in sparks.enumerated() {
            var positions: [CGPoint] = [], opacities: [Double] = [], times: [NSNumber] = [], fadeTimes: [NSNumber] = []
            for cycle in 0..<cycles {
                // A new spot every cycle, within the spark's own slice so they stay spread out.
                let slice = (Double(index) + Self.noise(index, cycle + 3)) / Double(sparks.count)
                let x = notch.minX - 14 + (notch.width + 28) * slice
                let isBeside = x < notch.minX + 6 || x > notch.maxX - 6
                let y = (isBeside ? notch.height * 0.35 : notch.height + 4) + 14 * Self.noise(index, cycle + 11)
                positions += [CGPoint(x: x, y: y), CGPoint(x: x, y: y + 5)]
                times += [NSNumber(value: Double(cycle) / Double(cycles)), NSNumber(value: Double(cycle + 1) / Double(cycles))]
                opacities += [0, 1]
                fadeTimes += [NSNumber(value: Double(cycle) / Double(cycles)), NSNumber(value: (Double(cycle) + 0.5) / Double(cycles))]
            }
            spark.position = positions[0]
            spark.opacity = Float(0.3 + 0.6 * Self.noise(index, 9)) // when holding still

            let duration = (2.4 + 2.2 * Self.noise(index, 1)) * Double(cycles)
            let offset = Self.noise(index, 2) * duration
            let move = CAKeyframeAnimation(keyPath: "position")
            move.values = positions.map { NSValue(point: $0) }
            move.keyTimes = times
            move.duration = duration
            animate(spark, with: move, offset: offset)
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.values = opacities + [0]
            fade.keyTimes = fadeTimes + [1]
            fade.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: opacities.count)
            fade.duration = duration
            animate(spark, with: fade, offset: offset)
        }
    }

    // MARK: - Helpers

    private func animate(_ layer: CALayer, with animation: CAPropertyAnimation, offset: Double = 0) {
        let key = animation.keyPath ?? ""
        guard isAnimated else { return layer.removeAnimation(forKey: key) }
        // Slow motion doesn't need the display's full frame rate.
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: 24, preferred: 15)
        animation.repeatCount = .infinity
        animation.beginTime = 1 + offset // seconds since the Mac started, so always in the past
        layer.add(animation, forKey: key)
    }

    private func withoutImplicitAnimation(_ changes: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        changes()
        CATransaction.commit()
    }

    /// Repeatable value in 0..<1.
    private static func noise(_ a: Int, _ b: Int) -> Double {
        let value = sin(Double(a) * 127.1 + Double(b) * 311.7) * 43758.5453
        return value - value.rounded(.down)
    }
}
