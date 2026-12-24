import CoreGraphics
import Foundation
import MenuCore

/// Scanned page images, one folder per menu.
nonisolated struct PageFiles {
    var root: URL

    func url(menu: UUID, page: Int) -> URL { root.appending(path: menu.uuidString).appending(path: "page-\(page).jpg") }

    @concurrent
    func save(_ image: CGImage, menu: UUID, page: Int) async throws {
        let url = url(menu: menu, page: page)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let data = PageImage.jpegData(from: image, quality: 0.7) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    func delete(menu: UUID, page: Int) { try? FileManager.default.removeItem(at: url(menu: menu, page: page)) }
    func deleteAll(menu: UUID) { try? FileManager.default.removeItem(at: root.appending(path: menu.uuidString)) }
    func deleteEverything() { try? FileManager.default.removeItem(at: root) }

    /// Moves pages scanned before their menu existed to the menu's own folder.
    func adopt(from temporary: UUID, to menu: UUID) {
        let destination = root.appending(path: menu.uuidString)
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.moveItem(at: root.appending(path: temporary.uuidString), to: destination)
    }

    @concurrent
    func totalBytes() async -> Int {
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey])?.compactMap { $0 as? URL } ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}
