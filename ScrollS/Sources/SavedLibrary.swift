import Foundation

#if os(iOS)
import Photos
#endif

struct SavedStitch: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let createdAt: Date
    let width: Int
    let height: Int
    let sourceCount: Int
    let imageFileName: String
    let thumbnailFileName: String
    var isFavorite: Bool
}

actor SavedLibraryStore {
    private let directory: URL
    private let indexURL: URL
    private var items: [SavedStitch] = []
    private var isLoaded = false

    init(directory: URL = SavedLibraryStore.defaultDirectory) {
        self.directory = directory
        self.indexURL = directory.appendingPathComponent("library.json")
    }

    func load() throws -> [SavedStitch] {
        if isLoaded { return items }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: indexURL.path) {
            let data = try Data(contentsOf: indexURL, options: [.mappedIfSafe])
            items = try JSONDecoder().decode([SavedStitch].self, from: data)
        }
        isLoaded = true
        sortItems()
        return items
    }

    func save(
        pngData: Data,
        thumbnailData: Data,
        width: Int,
        height: Int,
        sourceCount: Int,
        favorite: Bool
    ) throws -> (items: [SavedStitch], saved: SavedStitch) {
        _ = try load()

        let id = UUID()
        let imageFileName = "\(id.uuidString).png"
        let thumbnailFileName = "\(id.uuidString)-preview.png"
        let imageURL = directory.appendingPathComponent(imageFileName)
        let thumbnailURL = directory.appendingPathComponent(thumbnailFileName)

        do {
            try pngData.write(to: imageURL, options: .atomic)
            try thumbnailData.write(to: thumbnailURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: imageURL)
            try? FileManager.default.removeItem(at: thumbnailURL)
            throw error
        }

        let saved = SavedStitch(
            id: id,
            createdAt: Date(),
            width: width,
            height: height,
            sourceCount: sourceCount,
            imageFileName: imageFileName,
            thumbnailFileName: thumbnailFileName,
            isFavorite: favorite
        )
        items.append(saved)
        sortItems()
        do {
            try persist()
        } catch {
            items.removeAll { $0.id == id }
            try? FileManager.default.removeItem(at: imageURL)
            try? FileManager.default.removeItem(at: thumbnailURL)
            throw error
        }
        return (items, saved)
    }

    func toggleFavorite(id: UUID) throws -> [SavedStitch] {
        _ = try load()
        guard let index = items.firstIndex(where: { $0.id == id }) else { return items }
        items[index].isFavorite.toggle()
        let updatedFavorite = items[index].isFavorite
        sortItems()
        do {
            try persist()
        } catch {
            guard let rollbackIndex = items.firstIndex(where: { $0.id == id }) else {
                throw error
            }
            items[rollbackIndex].isFavorite = !updatedFavorite
            sortItems()
            throw error
        }
        return items
    }

    func delete(id: UUID) throws -> [SavedStitch] {
        _ = try load()
        guard let item = items.first(where: { $0.id == id }) else { return items }

        items.removeAll { $0.id == id }
        do {
            try persist()
        } catch {
            items.append(item)
            sortItems()
            throw error
        }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(item.imageFileName))
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(item.thumbnailFileName))
        return items
    }

    func thumbnailData(for item: SavedStitch) -> Data? {
        try? Data(
            contentsOf: directory.appendingPathComponent(item.thumbnailFileName),
            options: [.mappedIfSafe]
        )
    }

    func imageURL(for item: SavedStitch) -> URL {
        directory.appendingPathComponent(item.imageFileName)
    }

    private func sortItems() {
        items.sort {
            if $0.isFavorite != $1.isFavorite {
                return $0.isFavorite && !$1.isFavorite
            }
            return $0.createdAt > $1.createdAt
        }
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(items)
        try data.write(to: indexURL, options: .atomic)
    }

    nonisolated static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("ScrollS/Library", isDirectory: true)
    }
}

@MainActor
final class SavedLibrary: ObservableObject {
    @Published private(set) var items: [SavedStitch] = []
    @Published private(set) var isLoading = true
    @Published private(set) var isSaving = false
    @Published var message: String?

    private let store = SavedLibraryStore()

    init() {
        Task { await reload() }
    }

    func item(id: UUID?) -> SavedStitch? {
        guard let id else { return nil }
        return items.first { $0.id == id }
    }

    @discardableResult
    func save(
        pngData: Data,
        thumbnailData: Data,
        width: Int,
        height: Int,
        sourceCount: Int,
        favorite: Bool = false
    ) async throws -> SavedStitch {
        isSaving = true
        defer { isSaving = false }

        let result = try await store.save(
            pngData: pngData,
            thumbnailData: thumbnailData,
            width: width,
            height: height,
            sourceCount: sourceCount,
            favorite: favorite
        )
        items = result.items
        message = favorite ? "Saved to Favorites" : "Added to Library"
        return result.saved
    }

    @discardableResult
    func toggleFavorite(id: UUID) async -> Bool? {
        do {
            items = try await store.toggleFavorite(id: id)
            let isFavorite = items.first(where: { $0.id == id })?.isFavorite
            message = isFavorite == true ? "Added to Favorites" : "Removed from Favorites"
            return isFavorite
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    func delete(id: UUID) async {
        do {
            items = try await store.delete(id: id)
            message = "Deleted from Library"
        } catch {
            message = error.localizedDescription
        }
    }

    func thumbnailData(for item: SavedStitch) async -> Data? {
        await store.thumbnailData(for: item)
    }

    func imageURL(for item: SavedStitch) async -> URL {
        await store.imageURL(for: item)
    }

    private func reload() async {
        defer { isLoading = false }
        do {
            items = try await store.load()
        } catch {
            message = error.localizedDescription
        }
    }
}

#if os(iOS)
enum PhotoLibrarySaver {
    static func save(pngData: Data) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw PhotoLibrarySaveError.permissionDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: pngData, options: nil)
            } completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume(returning: ())
                } else {
                    continuation.resume(throwing: PhotoLibrarySaveError.saveFailed)
                }
            }
        }
    }
}

enum PhotoLibrarySaveError: LocalizedError {
    case permissionDenied
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Allow photo access in Settings to save this long screenshot."
        case .saveFailed:
            return "The long screenshot could not be saved to Photos."
        }
    }
}
#endif
