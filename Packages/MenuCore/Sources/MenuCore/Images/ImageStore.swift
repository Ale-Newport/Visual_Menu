import CoreGraphics
import Foundation
import ImageIO

/// Keeps dish pictures on disk so saved menus work offline.
public actor ImageStore {
    public nonisolated let directory: URL
    private let byteLimit: Int
    private var writesSinceTrim = 0

    public init(directory: URL, byteLimit: Int = 400_000_000) {
        self.directory = directory
        self.byteLimit = byteLimit
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // Pictures can be fetched again, so they should not weigh on the person's backup.
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    public nonisolated func url(for fileName: String) -> URL { directory.appending(path: fileName) }
    public nonisolated func contains(_ fileName: String) -> Bool { FileManager.default.fileExists(atPath: url(for: fileName).path) }

    /// Stores a picture at display size and returns its file name.
    public func save(_ image: CGImage, key: String) throws -> String {
        guard let data = PageImage.jpegData(from: image, quality: 0.82) else { throw CocoaError(.fileWriteUnknown) }
        let fileName = Self.fileName(for: key)
        try data.write(to: url(for: fileName), options: .atomic)
        writesSinceTrim += 1
        if writesSinceTrim >= 25 { trim() }
        return fileName
    }

    public func remove(_ fileName: String) {
        try? FileManager.default.removeItem(at: url(for: fileName))
    }

    public func removeAll() {
        for file in contents() { try? FileManager.default.removeItem(at: file.url) }
    }

    public func totalBytes() -> Int { contents().reduce(0) { $0 + $1.size } }

    /// Drops the pictures opened longest ago once the store outgrows its limit.
    private func trim() {
        writesSinceTrim = 0
        var files = contents()
        var total = files.reduce(0) { $0 + $1.size }
        files.sort { $0.used < $1.used }
        for file in files where total > byteLimit {
            try? FileManager.default.removeItem(at: file.url)
            total -= file.size
        }
    }

    private func contents() -> [(url: URL, size: Int, used: Date)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentAccessDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys))) ?? []
        return urls.filter { $0.pathExtension == "jpg" }.map { url in
            let values = try? url.resourceValues(forKeys: keys)
            return (url, values?.fileSize ?? 0, values?.contentAccessDate ?? .distantPast)
        }
    }

    /// A stable, file-system-safe name.
    static func fileName(for key: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in key.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        let readable = TextNormalizer.fold(key).prefix(36).replacing(" ", with: "-")
        return "\(readable)-\(String(hash, radix: 36)).jpg"
    }
}
