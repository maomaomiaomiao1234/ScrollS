import Foundation

@main
enum SavedLibrarySmokeTest {
    static func main() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScrollS-Library-Smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = SavedLibraryStore(directory: directory)
        let pngData = Data([0x89, 0x50, 0x4E, 0x47])

        let savedResult = try await store.save(
            pngData: pngData,
            thumbnailData: pngData,
            width: 1170,
            height: 6400,
            sourceCount: 3,
            favorite: false
        )

        precondition(savedResult.items.count == 1, "Expected one saved item")
        precondition(savedResult.saved.width == 1170, "Expected saved metadata")

        let favorited = try await store.toggleFavorite(id: savedResult.saved.id)
        precondition(favorited.first?.isFavorite == true, "Expected favorite toggle")

        let imageURL = await store.imageURL(for: savedResult.saved)
        precondition(FileManager.default.fileExists(atPath: imageURL.path), "Expected saved PNG")

        let remaining = try await store.delete(id: savedResult.saved.id)
        precondition(remaining.isEmpty, "Expected library deletion")

        print("SavedLibrary smoke test passed")
    }
}
