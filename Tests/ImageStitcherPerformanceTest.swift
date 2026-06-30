import AppKit
import Foundation

@main
enum ImageStitcherPerformanceTest {
    static func main() throws {
        let environment = ProcessInfo.processInfo.environment
        if let outputPath = environment["SCROLLS_WRITE_FIXTURE_PATH"] {
            let fixture = autoreleasepool {
                makeScreenshotData(width: 1170, height: 2532)
            }
            try fixture.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
            print("Wrote performance fixture")
            return
        }

        let fixture: Data
        if let fixturePath = environment["SCROLLS_FIXTURE_PATH"] {
            fixture = try Data(contentsOf: URL(fileURLWithPath: fixturePath), options: [.mappedIfSafe])
        } else {
            fixture = autoreleasepool {
                makeScreenshotData(width: 1170, height: 2532)
            }
        }
        let inputs = Array(repeating: fixture, count: 8)

        let start = ContinuousClock.now
        let result = try ImageStitcher.stitch(
            inputs,
            options: StitchOptions(
                outputWidth: 1170,
                autoDetectOverlap: false,
                manualOverlap: 180
            )
        )
        let elapsed = start.duration(to: .now)

        precondition(Int(result.pixelSize.width) == 1170, "Expected iPhone-class output width")
        precondition(Int(result.pixelSize.height) == 18_996, "Unexpected output height")
        precondition(!result.pngData.isEmpty, "Expected full-resolution PNG")
        precondition(!result.previewData.isEmpty, "Expected bounded preview")

        print(
            "ImageStitcher performance test passed: "
                + "\(Int(result.pixelSize.width))x\(Int(result.pixelSize.height)) in \(elapsed)"
        )
    }

    private static func makeScreenshotData(width: Int, height: Int) -> Data {
        let image = NSImage(size: CGSize(width: width, height: height))
        image.lockFocus()

        NSColor(calibratedRed: 0.96, green: 0.94, blue: 0.90, alpha: 1).setFill()
        NSBezierPath(rect: CGRect(x: 0, y: 0, width: width, height: height)).fill()

        for row in 0..<18 {
            let y = CGFloat(row * 136 + 48)
            NSColor(
                calibratedWhite: row.isMultiple(of: 2) ? 0.25 : 0.55,
                alpha: 1
            ).setFill()
            NSBezierPath(
                roundedRect: CGRect(x: 64, y: y, width: CGFloat(width - 128), height: 72),
                xRadius: 12,
                yRadius: 12
            ).fill()
        }

        image.unlockFocus()
        guard
            let tiffData = image.tiffRepresentation,
            let representation = NSBitmapImageRep(data: tiffData),
            let pngData = representation.representation(using: .png, properties: [:])
        else {
            preconditionFailure("Could not encode performance fixture")
        }
        return pngData
    }
}
