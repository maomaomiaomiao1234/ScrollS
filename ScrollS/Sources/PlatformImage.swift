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

enum PlatformImageBridge {
    static func image(from data: Data) -> NativeImage? {
        #if os(iOS)
        return UIImage(data: data)
        #elseif os(macOS)
        return NSImage(data: data)
        #endif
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

    static func displaySize(for image: NativeImage) -> CGSize {
        #if os(iOS)
        return image.size
        #elseif os(macOS)
        return image.size
        #endif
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
