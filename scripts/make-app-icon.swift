// Draws Ledge's app icon (the dark screen with a glowing notch) and writes every size
// the macOS asset catalog needs. Run from the repository root:
//
//     swift scripts/make-app-icon.swift
//
// Layout follows Apple's macOS icon grid: an 824 x 824 rounded square centred on a
// 1024 x 1024 canvas, leaving room for the drop shadow.

import AppKit
import SwiftUI

/// Same silhouette as `Ledge/Notch/NotchShape.swift`.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let top = min(topRadius, rect.width / 4)
        let bottom = min(bottomRadius, rect.height / 2, (rect.width - 2 * top) / 2)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.minX + top, y: rect.minY + top),
                          control: CGPoint(x: rect.minX + top, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        path.addQuadCurve(to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
                          control: CGPoint(x: rect.minX + top, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
                          control: CGPoint(x: rect.maxX - top, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY),
                          control: CGPoint(x: rect.maxX - top, y: rect.minY))
        path.closeSubpath()
        return path
    }
}

/// The badge, designed on a 96-point square and scaled up to the icon body.
struct LedgeIcon: View {
    var body: some View {
        let s: CGFloat = 824 / 96
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 22 * s, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.22), Color(white: 0.08)],
                                     startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: 22 * s, style: .continuous)
                .strokeBorder(.white.opacity(0.12), lineWidth: 1 * s)
            NotchShape(topRadius: 5 * s, bottomRadius: 12 * s)
                .fill(.black)
                .frame(width: 50 * s, height: 20 * s)
                .shadow(color: .cyan.opacity(0.6), radius: 8 * s, y: 2 * s)
                .padding(.top, 1 * s)
            HStack(spacing: 5 * s) {
                Circle().fill(.cyan).frame(width: 6 * s, height: 6 * s)
                Capsule().fill(.white.opacity(0.85)).frame(width: 18 * s, height: 4 * s)
            }
            .padding(.top, 8 * s)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22 * s, style: .continuous))
        .frame(width: 824, height: 824)
        .shadow(color: .black.opacity(0.3), radius: 12, y: 10)
        .frame(width: 1024, height: 1024)
    }
}

let output = URL(fileURLWithPath: "Ledge/Assets.xcassets/AppIcon.appiconset")
let sizes: [(points: Int, scale: Int)] = [16, 32, 128, 256, 512].flatMap { [($0, 1), ($0, 2)] }

MainActor.assumeIsolated {
    var images: [String] = []
    for (points, scale) in sizes {
        let pixels = points * scale
        let renderer = ImageRenderer(content: LedgeIcon())
        renderer.scale = CGFloat(pixels) / 1024
        guard let cgImage = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
        else { fatalError("Couldn't render \(pixels) px") }
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try! png.write(to: output.appendingPathComponent(name))
        images.append(#"    { "filename" : "\#(name)", "idiom" : "mac", "scale" : "\#(scale)x", "size" : "\#(points)x\#(points)" }"#)
        print("\(name)  \(cgImage.width)x\(cgImage.height)")
    }
    let json = "{\n  \"images\" : [\n" + images.joined(separator: ",\n")
        + "\n  ],\n  \"info\" : { \"author\" : \"xcode\", \"version\" : 1 }\n}\n"
    try! json.write(to: output.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}
