import Foundation
import PhotosUI
import SwiftUI

struct ScreenshotItem: Identifiable {
    let id = UUID()
    let sourceData: Data
    let thumbnail: NativeImage
    let name: String
    let pixelSize: CGSize
}

@MainActor
final class StitchViewModel: ObservableObject {
    @Published private(set) var items: [ScreenshotItem] = []
    @Published private(set) var resultPreviewImage: NativeImage?
    @Published private(set) var resultData: Data?
    @Published private(set) var resultPreviewData: Data?
    @Published private(set) var resultSize: CGSize?
    @Published private(set) var detectedOverlaps: [Int] = []
    @Published private(set) var savedItemID: UUID?
    @Published private(set) var resultRevision = 0
    @Published var outputWidth = 1170 {
        didSet { invalidateResultIfNeeded() }
    }
    @Published var autoDetectOverlap = true {
        didSet { invalidateResultIfNeeded() }
    }
    @Published var manualOverlap = 0 {
        didSet { invalidateResultIfNeeded() }
    }
    @Published private(set) var isImporting = false
    @Published private(set) var isRendering = false
    @Published private(set) var operationProgress: Double?
    @Published private(set) var operationLabel: String?
    @Published var message: String?

    private var renderTask: Task<Void, Never>?

    var isWorking: Bool {
        isImporting || isRendering
    }

    var canStitch: Bool {
        !items.isEmpty && !isWorking
    }

    var canExport: Bool {
        resultData != nil
    }

    var sourceCount: Int {
        items.count
    }

    func loadPickerItems(_ pickerItems: [PhotosPickerItem]) async {
        guard !pickerItems.isEmpty, !isImporting else { return }
        beginImport(total: pickerItems.count)
        defer { endImport() }

        var loaded: [ScreenshotItem] = []
        loaded.reserveCapacity(pickerItems.count)

        for (index, item) in pickerItems.enumerated() {
            guard !Task.isCancelled else { break }
            operationLabel = "Importing \(index + 1) of \(pickerItems.count)"

            do {
                if let data = try await item.loadTransferable(type: Data.self),
                   let screenshot = await prepareScreenshot(data: data, name: "Photo \(index + 1)") {
                    loaded.append(screenshot)
                }
            } catch {
                message = error.localizedDescription
            }

            operationProgress = Double(index + 1) / Double(pickerItems.count)
        }

        append(loaded)
    }

    func loadFiles(_ urls: [URL]) async {
        guard !urls.isEmpty, !isImporting else { return }
        beginImport(total: urls.count)
        defer { endImport() }

        var loaded: [ScreenshotItem] = []
        loaded.reserveCapacity(urls.count)

        for (index, url) in urls.enumerated() {
            guard !Task.isCancelled else { break }
            operationLabel = "Importing \(index + 1) of \(urls.count)"

            do {
                let payload = try await Task.detached(priority: .userInitiated) {
                    let didStartAccessing = url.startAccessingSecurityScopedResource()
                    defer {
                        if didStartAccessing {
                            url.stopAccessingSecurityScopedResource()
                        }
                    }

                    let data = try Data(contentsOf: url, options: [.mappedIfSafe])
                    return PlatformImageBridge.prepareImport(from: data)
                }.value

                if let payload, let screenshot = makeScreenshotItem(payload: payload, name: url.lastPathComponent) {
                    loaded.append(screenshot)
                }
            } catch {
                message = error.localizedDescription
            }

            operationProgress = Double(index + 1) / Double(urls.count)
        }

        append(loaded)
    }

    func stitch() {
        guard canStitch else { return }
        renderTask?.cancel()

        let sources = items.map(\.sourceData)
        let options = StitchOptions(
            outputWidth: outputWidth,
            autoDetectOverlap: autoDetectOverlap,
            manualOverlap: manualOverlap
        )

        isRendering = true
        operationProgress = nil
        operationLabel = "Building long screenshot"
        message = nil

        renderTask = Task { [weak self] in
            guard let self else { return }
            do {
                let worker = Task.detached(priority: .userInitiated) {
                    try ImageStitcher.stitch(sources, options: options)
                }
                let stitched = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                try Task.checkCancellation()

                guard let previewImage = PlatformImageBridge.image(from: stitched.previewData) else {
                    throw StitchError.renderFailed
                }

                resultPreviewImage = previewImage
                resultData = stitched.pngData
                resultPreviewData = stitched.previewData
                resultSize = stitched.pixelSize
                detectedOverlaps = stitched.overlaps
                savedItemID = nil
                resultRevision += 1
                message = "Generated \(Int(stitched.pixelSize.width)) x \(Int(stitched.pixelSize.height)) PNG"
            } catch is CancellationError {
                message = "Rendering cancelled"
            } catch {
                message = error.localizedDescription
            }

            isRendering = false
            operationLabel = nil
            operationProgress = nil
        }
    }

    func cancelRendering() {
        renderTask?.cancel()
    }

    func remove(id: UUID) {
        renderTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            items.removeAll { $0.id == id }
        }
        resetResult()
    }

    func moveUp(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), index > 0 else { return }
        renderTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            items.swapAt(index, index - 1)
        }
        resetResult()
    }

    func moveDown(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), index < items.count - 1 else { return }
        renderTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            items.swapAt(index, index + 1)
        }
        resetResult()
    }

    func clear() {
        renderTask?.cancel()
        withAnimation(.snappy(duration: 0.2)) {
            items.removeAll(keepingCapacity: false)
        }
        resetResult()
        message = nil
    }

    func markSaved(id: UUID) {
        savedItemID = id
        message = "Added to Library"
    }

    func position(of id: UUID) -> Int? {
        items.firstIndex { $0.id == id }
    }

    private func prepareScreenshot(data: Data, name: String) async -> ScreenshotItem? {
        let payload = await Task.detached(priority: .userInitiated) {
            PlatformImageBridge.prepareImport(from: data)
        }.value

        guard let payload else { return nil }
        return makeScreenshotItem(payload: payload, name: name)
    }

    private func makeScreenshotItem(payload: PreparedImageImport, name: String) -> ScreenshotItem? {
        guard let thumbnail = PlatformImageBridge.image(from: payload.thumbnailData) else {
            return nil
        }

        return ScreenshotItem(
            sourceData: payload.sourceData,
            thumbnail: thumbnail,
            name: name,
            pixelSize: CGSize(width: payload.pixelWidth, height: payload.pixelHeight)
        )
    }

    private func beginImport(total: Int) {
        isImporting = true
        operationProgress = 0
        operationLabel = "Importing 0 of \(total)"
        message = nil
    }

    private func endImport() {
        isImporting = false
        operationProgress = nil
        operationLabel = nil
    }

    private func append(_ screenshots: [ScreenshotItem]) {
        guard !screenshots.isEmpty else {
            message = "No supported screenshots were found."
            return
        }

        withAnimation(.snappy(duration: 0.2)) {
            items.append(contentsOf: screenshots)
        }
        resetResult()
        message = "Added \(screenshots.count) screenshot\(screenshots.count == 1 ? "" : "s")"
    }

    private func invalidateResultIfNeeded() {
        if isRendering {
            renderTask?.cancel()
        }
        guard resultData != nil else { return }
        resetResult()
        message = "Output settings changed. Generate again to refresh the result."
    }

    private func resetResult() {
        resultPreviewImage = nil
        resultData = nil
        resultPreviewData = nil
        resultSize = nil
        detectedOverlaps = []
        savedItemID = nil
    }
}
