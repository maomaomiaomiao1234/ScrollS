import CoreGraphics
import Foundation
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
import UIKit
typealias NativeImage = UIImage
#elseif os(macOS)
import AppKit
typealias NativeImage = NSImage
#endif

struct PreparedImageImport: Sendable {
    let sourceData: Data
    let thumbnailData: Data
    let pixelWidth: Int
    let pixelHeight: Int
}

enum PlatformImageBridge {
    static func image(from data: Data) -> NativeImage? {
        #if os(iOS)
        return UIImage(data: data)
        #elseif os(macOS)
        return NSImage(data: data)
        #endif
    }

    static func prepareImport(from data: Data, thumbnailMaxPixelSize: Int = 160) -> PreparedImageImport? {
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let dimensions = pixelDimensions(from: source),
            let thumbnail = thumbnail(from: source, maxPixelSize: thumbnailMaxPixelSize),
            let thumbnailData = pngData(from: thumbnail)
        else {
            return nil
        }

        return PreparedImageImport(
            sourceData: data,
            thumbnailData: thumbnailData,
            pixelWidth: dimensions.width,
            pixelHeight: dimensions.height
        )
    }

    static func cgImage(from data: Data, targetPixelWidth: Int) -> CGImage? {
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let dimensions = pixelDimensions(from: source)
        else {
            return nil
        }

        let boundedWidth = max(1, min(targetPixelWidth, dimensions.width))
        let targetHeight = Int(
            (CGFloat(dimensions.height) * CGFloat(boundedWidth) / CGFloat(dimensions.width))
                .rounded(.up)
        )
        return thumbnail(from: source, maxPixelSize: max(boundedWidth, targetHeight))
    }

    static func pixelDimensions(from data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return pixelDimensions(from: source)
    }

    static func cgImage(from image: NativeImage) -> CGImage? {
        #if os(iOS)
        if image.imageOrientation == .up, let cgImage = image.cgImage {
            return cgImage
        }

        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return rendered.cgImage
        #elseif os(macOS)
        var proposedRect = CGRect(origin: .zero, size: image.size)
        return image.cgImage(forProposedRect: &proposedRect, context: nil, hints: nil)
        #endif
    }

    static func nativeImage(from cgImage: CGImage) -> NativeImage {
        #if os(iOS)
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
        #elseif os(macOS)
        return NSImage(cgImage: cgImage, size: CGSize(width: cgImage.width, height: cgImage.height))
        #endif
    }

    static func pngData(from cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }

        CGImageDestinationAddImage(destination, cgImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }

        return data as Data
    }

    static func previewData(from cgImage: CGImage, maximumPixelCount: Int = 4_000_000) -> Data? {
        let aspectRatio = CGFloat(cgImage.height) / CGFloat(cgImage.width)
        let pixelLimitedWidth = sqrt(CGFloat(maximumPixelCount) / max(aspectRatio, 1))
        let targetWidth = max(96, min(CGFloat(cgImage.width), 720, pixelLimitedWidth))
        let targetHeight = max(1, (targetWidth * aspectRatio).rounded(.toNearestOrAwayFromZero))

        guard
            let context = CGContext(
                data: nil,
                width: Int(targetWidth),
                height: Int(targetHeight),
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            return nil
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
        guard let preview = context.makeImage() else { return nil }
        return pngData(from: preview)
    }

    static func displaySize(for image: NativeImage) -> CGSize {
        #if os(iOS)
        return image.size
        #elseif os(macOS)
        return image.size
        #endif
    }

    private static func thumbnail(from source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func pixelDimensions(from source: CGImageSource) -> (width: Int, height: Int)? {
        guard
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let rawWidth = properties[kCGImagePropertyPixelWidth] as? NSNumber,
            let rawHeight = properties[kCGImagePropertyPixelHeight] as? NSNumber
        else {
            return nil
        }

        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let swapsAxes = [5, 6, 7, 8].contains(orientation)
        return swapsAxes
            ? (rawHeight.intValue, rawWidth.intValue)
            : (rawWidth.intValue, rawHeight.intValue)
    }
}

struct NativeImageView: View {
    let image: NativeImage

    var body: some View {
        #if os(iOS)
        Image(uiImage: image)
            .resizable()
        #elseif os(macOS)
        Image(nsImage: image)
            .resizable()
        #endif
    }
}
