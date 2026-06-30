import CoreGraphics
import Foundation

struct StitchOptions: Equatable {
    var outputWidth: Int = 1440
    var autoDetectOverlap: Bool = true
    var manualOverlap: Int = 0
}

struct StitchResult {
    let pngData: Data
    let previewData: Data
    let pixelSize: CGSize
    let overlaps: [Int]
}

enum StitchError: LocalizedError {
    case noImages
    case unreadableImage
    case outputTooLarge(width: Int, height: Int)
    case renderFailed
    case exportFailed

    var errorDescription: String? {
        switch self {
        case .noImages:
            return "Add at least one screenshot before stitching."
        case .unreadableImage:
            return "One of the selected images could not be decoded."
        case .outputTooLarge(let width, let height):
            return "The generated image would be too large (\(width)x\(height) px). Reduce the output width or remove some screenshots."
        case .renderFailed:
            return "ScrollS could not render the long screenshot."
        case .exportFailed:
            return "ScrollS rendered the image but could not encode the PNG file."
        }
    }
}

enum ImageStitcher {
    #if os(iOS)
    private static let maximumOutputPixels = 30_000_000
    #else
    private static let maximumOutputPixels = 64_000_000
    #endif

    private struct PreparedImage {
        let data: Data
        let drawSize: CGSize
    }

    private struct GraySample {
        let width: Int
        let height: Int
        let pixels: [UInt8]
    }

    static func stitch(_ imageData: [Data], options: StitchOptions) throws -> StitchResult {
        guard !imageData.isEmpty else { throw StitchError.noImages }
        try Task.checkCancellation()

        let sourceDimensions = try imageData.map { data -> (width: Int, height: Int) in
            guard let dimensions = PlatformImageBridge.pixelDimensions(from: data) else {
                throw StitchError.unreadableImage
            }
            return dimensions
        }

        let widest = sourceDimensions.map(\.width).max() ?? options.outputWidth
        let outputWidth = min(max(options.outputWidth, 320), widest)
        let prepared = try zip(imageData, sourceDimensions).map { pair -> PreparedImage in
            let (data, dimensions) = pair
            try Task.checkCancellation()
            let scale = CGFloat(outputWidth) / CGFloat(dimensions.width)
            let height = CGFloat(dimensions.height) * scale
            return PreparedImage(
                data: data,
                drawSize: CGSize(width: CGFloat(outputWidth), height: height.rounded(.toNearestOrAwayFromZero))
            )
        }

        let overlaps = try calculateOverlaps(for: prepared, options: options)
        let totalHeight = prepared.enumerated().reduce(CGFloat.zero) { partial, pair in
            let overlap = pair.offset == 0 ? 0 : CGFloat(overlaps[pair.offset - 1])
            return partial + pair.element.drawSize.height - overlap
        }
        let outputHeight = Int(totalHeight.rounded(.toNearestOrAwayFromZero))

        guard outputWidth * outputHeight <= maximumOutputPixels else {
            throw StitchError.outputTooLarge(width: outputWidth, height: outputHeight)
        }

        guard
            let context = CGContext(
                data: nil,
                width: outputWidth,
                height: outputHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else {
            throw StitchError.renderFailed
        }

        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 0.980, green: 0.973, blue: 0.957, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: outputWidth, height: outputHeight))

        var y = CGFloat(outputHeight)
        for index in prepared.indices {
            try Task.checkCancellation()
            let preparedImage = prepared[index]
            let overlap = index == 0 ? 0 : CGFloat(overlaps[index - 1])
            y -= preparedImage.drawSize.height - overlap

            try autoreleasepool {
                guard let image = PlatformImageBridge.cgImage(
                    from: preparedImage.data,
                    targetPixelWidth: outputWidth
                ) else {
                    throw StitchError.unreadableImage
                }

                context.draw(
                    image,
                    in: CGRect(
                        x: 0,
                        y: y,
                        width: preparedImage.drawSize.width,
                        height: preparedImage.drawSize.height
                    )
                )
            }
        }

        guard let cgImage = context.makeImage() else {
            throw StitchError.renderFailed
        }
        guard let pngData = PlatformImageBridge.pngData(from: cgImage) else {
            throw StitchError.exportFailed
        }
        guard let previewData = PlatformImageBridge.previewData(from: cgImage) else {
            throw StitchError.renderFailed
        }

        return StitchResult(
            pngData: pngData,
            previewData: previewData,
            pixelSize: CGSize(width: outputWidth, height: outputHeight),
            overlaps: overlaps
        )
    }

    private static func calculateOverlaps(for images: [PreparedImage], options: StitchOptions) throws -> [Int] {
        guard images.count > 1 else { return [] }

        var overlaps: [Int] = []
        overlaps.reserveCapacity(images.count - 1)

        for index in images.indices.dropFirst() {
            try Task.checkCancellation()
            if options.autoDetectOverlap {
                overlaps.append(detectOverlap(previous: images[index - 1], next: images[index]))
            } else {
                overlaps.append(min(max(options.manualOverlap, 0), Int(images[index].drawSize.height * 0.45)))
            }
        }
        return overlaps
    }

    private static func detectOverlap(previous: PreparedImage, next: PreparedImage) -> Int {
        guard
            let previousImage = PlatformImageBridge.cgImage(from: previous.data, targetPixelWidth: 96),
            let nextImage = PlatformImageBridge.cgImage(from: next.data, targetPixelWidth: 96),
            let previousSample = makeGraySample(from: previousImage, width: 96),
            let nextSample = makeGraySample(from: nextImage, width: 96)
        else {
            return 0
        }

        let maximumOutputOverlap = min(480, Int(min(previous.drawSize.height, next.drawSize.height) * 0.45))
        let minimumOutputOverlap = min(72, maximumOutputOverlap)
        guard maximumOutputOverlap > minimumOutputOverlap else { return 0 }

        let sampleScale = CGFloat(previousSample.height) / previous.drawSize.height
        let minimumRows = max(12, Int(CGFloat(minimumOutputOverlap) * sampleScale))
        let maximumRows = min(previousSample.height, nextSample.height, Int(CGFloat(maximumOutputOverlap) * sampleScale))
        guard maximumRows > minimumRows else { return 0 }

        var bestRows = 0
        var bestScore = Double.greatestFiniteMagnitude

        for overlapRows in stride(from: minimumRows, through: maximumRows, by: 4) {
            if Task.isCancelled { return 0 }
            let score = differenceScore(previous: previousSample, next: nextSample, overlapRows: overlapRows)
            if score < bestScore {
                bestRows = overlapRows
                bestScore = score
            }
        }

        guard bestScore < 16 else { return 0 }
        return Int((CGFloat(bestRows) / sampleScale).rounded(.toNearestOrAwayFromZero))
    }

    private static func makeGraySample(from image: CGImage, width: Int) -> GraySample? {
        let height = max(1, Int((CGFloat(image.height) * CGFloat(width) / CGFloat(image.width)).rounded(.toNearestOrAwayFromZero)))
        var pixels = [UInt8](repeating: 0, count: width * height)

        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let baseAddress = buffer.baseAddress,
                let context = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )
            else {
                return false
            }

            context.interpolationQuality = .low
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard rendered else { return nil }
        return GraySample(width: width, height: height, pixels: pixels)
    }

    private static func differenceScore(previous: GraySample, next: GraySample, overlapRows: Int) -> Double {
        let rowStep = 3
        let columnStep = 3
        var total = 0
        var count = 0

        for y in stride(from: 0, to: overlapRows, by: rowStep) {
            let previousY = previous.height - overlapRows + y
            let nextY = y
            guard previousY >= 0, nextY < next.height else { continue }

            for x in stride(from: 0, to: previous.width, by: columnStep) {
                let previousPixel = previous.pixels[previousY * previous.width + x]
                let nextPixel = next.pixels[nextY * next.width + x]
                total += abs(Int(previousPixel) - Int(nextPixel))
                count += 1
            }
        }

        guard count > 0 else { return Double.greatestFiniteMagnitude }
        return Double(total) / Double(count)
    }
}
