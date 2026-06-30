import AppKit
import Foundation

@main
enum ImageStitcherSmokeTest {
    static func main() throws {
        let first = makeImageData(
            width: 200,
            height: 200,
            base: NSColor(calibratedRed: 0.90, green: 0.80, blue: 0.72, alpha: 1),
            overlap: NSColor(calibratedRed: 0.20, green: 0.24, blue: 0.28, alpha: 1),
            overlapAtBottom: true
        )
        let second = makeImageData(
            width: 200,
            height: 200,
            base: NSColor(calibratedRed: 0.72, green: 0.84, blue: 0.88, alpha: 1),
            overlap: NSColor(calibratedRed: 0.20, green: 0.24, blue: 0.28, alpha: 1),
            overlapAtBottom: false
        )

        let result = try ImageStitcher.stitch(
            [first, second],
            options: StitchOptions(outputWidth: 200, autoDetectOverlap: false, manualOverlap: 50)
        )

        precondition(Int(result.pixelSize.width) == 200, "Expected 200 px width")
        precondition(Int(result.pixelSize.height) == 350, "Expected 350 px height after overlap trim")
        precondition(result.pngData.starts(with: [0x89, 0x50, 0x4E, 0x47]), "Expected PNG output")
        precondition(!result.previewData.isEmpty, "Expected a lightweight preview")

        print("ImageStitcher smoke test passed: \(Int(result.pixelSize.width))x\(Int(result.pixelSize.height))")
    }

    private static func makeImageData(
        width: Int,
        height: Int,
        base: NSColor,
        overlap: NSColor,
        overlapAtBottom: Bool
    ) -> Data {
        let size = CGSize(width: width, height: height)
        let image = NSImage(size: size)
        image.lockFocus()

        base.setFill()
        NSBezierPath(rect: CGRect(origin: .zero, size: size)).fill()

        overlap.setFill()
        let overlapRect = overlapAtBottom
            ? CGRect(x: 0, y: 0, width: width, height: 50)
            : CGRect(x: 0, y: height - 50, width: width, height: 50)
        NSBezierPath(rect: overlapRect).fill()

        image.unlockFocus()
        guard
            let tiffData = image.tiffRepresentation,
            let representation = NSBitmapImageRep(data: tiffData),
            let pngData = representation.representation(using: .png, properties: [:])
        else {
            preconditionFailure("Could not encode fixture")
        }
        return pngData
    }
}
