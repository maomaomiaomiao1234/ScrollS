import Foundation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ScreenshotItem: Identifiable, Equatable {
    let id = UUID()
    let image: NativeImage
    let name: String
    let pixelSize: CGSize
}

@MainActor
final class StitchViewModel: ObservableObject {
    @Published var items: [ScreenshotItem] = []
    @Published var resultImage: NativeImage?
    @Published var resultData: Data?
    @Published var resultSize: CGSize?
    @Published var detectedOverlaps: [Int] = []
    @Published var outputWidth = 1440
    @Published var autoDetectOverlap = true
    @Published var manualOverlap = 0
    @Published var isWorking = false
    @Published var message: String?

    var canStitch: Bool {
        !items.isEmpty && !isWorking
    }

    var canExport: Bool {
        resultData != nil
    }

    func loadPickerItems(_ pickerItems: [PhotosPickerItem]) async {
        guard !pickerItems.isEmpty else { return }
        isWorking = true
        defer { isWorking = false }

        var loaded: [ScreenshotItem] = []
        for (index, item) in pickerItems.enumerated() {
            do {
                if let data = try await item.loadTransferable(type: Data.self),
                   let screenshot = makeScreenshotItem(data: data, name: "Photo \(index + 1)") {
                    loaded.append(screenshot)
                }
            } catch {
                message = error.localizedDescription
            }
        }

        append(loaded)
    }

    func loadFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }

        var loaded: [ScreenshotItem] = []
        for url in urls {
            let didStartAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if didStartAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            do {
                let data = try Data(contentsOf: url)
                if let screenshot = makeScreenshotItem(data: data, name: url.lastPathComponent) {
                    loaded.append(screenshot)
                }
            } catch {
                message = error.localizedDescription
            }
        }

        append(loaded)
    }

    func stitch() {
        guard canStitch else { return }
        isWorking = true
        defer { isWorking = false }

        do {
            let options = StitchOptions(
                outputWidth: outputWidth,
                autoDetectOverlap: autoDetectOverlap,
                manualOverlap: manualOverlap
            )
            let stitched = try ImageStitcher.stitch(items.map(\.image), options: options)
            resultImage = stitched.image
            resultData = stitched.pngData
            resultSize = stitched.pixelSize
            detectedOverlaps = stitched.overlaps
            message = "Generated \(Int(stitched.pixelSize.width)) x \(Int(stitched.pixelSize.height)) PNG"
        } catch {
            message = error.localizedDescription
        }
    }

    func remove(_ offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        resetResult()
    }

    func move(from source: IndexSet, to destination: Int) {
        items.move(fromOffsets: source, toOffset: destination)
        resetResult()
    }

    func clear() {
        items.removeAll()
        resetResult()
        message = nil
    }

    private func append(_ screenshots: [ScreenshotItem]) {
        guard !screenshots.isEmpty else {
            message = "No supported screenshots were found."
            return
        }

        items.append(contentsOf: screenshots)
        resetResult()
        message = "Added \(screenshots.count) screenshot\(screenshots.count == 1 ? "" : "s")"
    }

    private func makeScreenshotItem(data: Data, name: String) -> ScreenshotItem? {
        guard
            let image = PlatformImageBridge.image(from: data),
            let cgImage = PlatformImageBridge.cgImage(from: image)
        else {
            return nil
        }

        return ScreenshotItem(
            image: image,
            name: name,
            pixelSize: CGSize(width: cgImage.width, height: cgImage.height)
        )
    }

    private func resetResult() {
        resultImage = nil
        resultData = nil
        resultSize = nil
        detectedOverlaps = []
    }
}
