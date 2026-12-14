import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum ImageFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg, heic, webp, png, tiff

    var id: String { rawValue }

    var label: String {
        switch self {
        case .jpeg: "JPEG"
        case .heic: "HEIC"
        case .webp: "WebP"
        case .png: "PNG"
        case .tiff: "TIFF"
        }
    }

    var utType: UTType {
        switch self {
        case .jpeg: .jpeg
        case .heic: .heic
        case .webp: .webP
        case .png: .png
        case .tiff: .tiff
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .heic: "heic"
        case .webp: "webp"
        case .png: "png"
        case .tiff: "tiff"
        }
    }

    /// Lossy formats take a quality setting; PNG and TIFF are lossless.
    var supportsQuality: Bool {
        self == .jpeg || self == .heic || self == .webp
    }

    var supportsTransparency: Bool {
        self != .jpeg
    }

    /// Formats this Mac's ImageIO can write (WebP writing depends on the macOS version).
    static let writable: [ImageFormat] = {
        let identifiers = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])
        return allCases.filter { identifiers.contains($0.utType.identifier) }
    }()
}

enum MaxImageSize: Int, CaseIterable, Identifiable, Sendable {
    case original = 0
    case px2560 = 2560
    case px1920 = 1920
    case px1280 = 1280
    case px800 = 800

    var id: Int { rawValue }

    var label: String {
        self == .original ? "Full" : "\(rawValue)"
    }

    /// Longest edge in pixels, or nil to keep the original size.
    var pixels: Int? {
        self == .original ? nil : rawValue
    }
}

struct ConversionSettings: Equatable, Sendable {
    var format: ImageFormat
    var quality: Double
    var maxSize: MaxImageSize
    var keepMetadata: Bool
}

struct ConversionOutput: Sendable {
    let url: URL
    let originalBytes: Int64
    let outputBytes: Int64
    let pixelWidth: Int
    let pixelHeight: Int

    /// Negative when the file got smaller, e.g. -0.62 for 62% smaller.
    var sizeChange: Double {
        guard originalBytes > 0 else { return 0 }
        return Double(outputBytes - originalBytes) / Double(originalBytes)
    }
}

enum ConversionError: LocalizedError {
    case unreadable
    case unsupportedFormat
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .unreadable: "Couldn't read this image"
        case .unsupportedFormat: "This Mac can't write that format"
        case .writeFailed: "Couldn't save the converted image"
        }
    }
}

/// Converts, compresses and resizes images with ImageIO. Never overwrites the original:
/// output goes next to it (or to Downloads if that folder isn't writable) with a new name.
enum ImageConverter {
    static func isImage(_ url: URL) -> Bool {
        guard url.isFileURL,
              let type = (try? url.resourceValues(forKeys: [.contentTypeKey]))?.contentType
                ?? UTType(filenameExtension: url.pathExtension)
        else { return false }
        return type.conforms(to: .image)
    }

    static func convert(_ url: URL, settings: ConversionSettings) throws -> ConversionOutput {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { throw ConversionError.unreadable }

        // The thumbnail API resizes and applies EXIF orientation in one step.
        let longestEdge = max(width, height)
        let targetEdge = min(longestEdge, settings.maxSize.pixels ?? longestEdge)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: targetEdge,
        ]
        guard var image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw ConversionError.unreadable
        }

        // JPEG has no transparency: put transparent areas on white instead of black.
        if !settings.format.supportsTransparency, image.hasAlpha, let flattened = flattenedOnWhite(image) {
            image = flattened
        }

        let outputURL = makeOutputURL(for: url, format: settings.format)
        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL, settings.format.utType.identifier as CFString, 1, nil
        ) else { throw ConversionError.unsupportedFormat }

        var outputProperties: [CFString: Any] = [:]
        if settings.keepMetadata {
            outputProperties = properties
            outputProperties.removeValue(forKey: kCGImagePropertyPixelWidth)
            outputProperties.removeValue(forKey: kCGImagePropertyPixelHeight)
            // Orientation was applied to the pixels above.
            outputProperties[kCGImagePropertyOrientation] = 1
            if var tiff = outputProperties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                outputProperties[kCGImagePropertyTIFFDictionary] = tiff
            }
        }
        if settings.format.supportsQuality {
            outputProperties[kCGImageDestinationLossyCompressionQuality] = settings.quality
        }

        CGImageDestinationAddImage(destination, image, outputProperties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: outputURL)
            throw ConversionError.writeFailed
        }

        return ConversionOutput(
            url: outputURL,
            originalBytes: fileSize(url),
            outputBytes: fileSize(outputURL),
            pixelWidth: image.width,
            pixelHeight: image.height
        )
    }

    // MARK: - Helpers

    private static func makeOutputURL(for url: URL, format: ImageFormat) -> URL {
        let fileManager = FileManager.default
        var folder = url.deletingLastPathComponent()
        if !fileManager.isWritableFile(atPath: folder.path) {
            folder = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? folder
        }
        let baseName = url.deletingPathExtension().lastPathComponent

        var candidate = folder.appendingPathComponent(baseName).appendingPathExtension(format.fileExtension)
        var attempt = 1
        while fileManager.fileExists(atPath: candidate.path) {
            let suffix = attempt == 1 ? "-ledge" : "-ledge-\(attempt)"
            candidate = folder.appendingPathComponent(baseName + suffix).appendingPathExtension(format.fileExtension)
            attempt += 1
        }
        return candidate
    }

    private static func flattenedOnWhite(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage()
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.int64Value ?? 0
    }
}

private extension CGImage {
    var hasAlpha: Bool {
        switch alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }
}
