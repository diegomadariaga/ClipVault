import CryptoKit
import Foundation

public struct StoredImageResult: Sendable, Equatable {
    public let contentHash: String
    public let imageRelPath: String
    public let thumbnailRelPath: String?
    public let storedBytes: Int
    public let originalBytes: Int
}

public final class ImageStore: Sendable {
    public let baseDirectoryURL: URL
    public let imagesDirectoryURL: URL
    public let thumbsDirectoryURL: URL

    public init(baseDirectoryURL: URL = AppSettings.defaultDirectoryURL) throws {
        self.baseDirectoryURL = baseDirectoryURL
        self.imagesDirectoryURL = baseDirectoryURL.appendingPathComponent("images", isDirectory: true)
        self.thumbsDirectoryURL = baseDirectoryURL.appendingPathComponent("thumbs", isDirectory: true)

        let fm = FileManager.default
        try fm.createDirectory(at: imagesDirectoryURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: thumbsDirectoryURL, withIntermediateDirectories: true)
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(of string: String) -> String {
        sha256Hex(of: Data(string.utf8))
    }

    public func saveImage(rawData: Data) throws -> StoredImageResult {
        let normalized = CompressionService.normalizeInitialImage(rawData)
        let hash = Self.sha256Hex(of: normalized.data)
        let imageRelPath = "images/\(hash).\(normalized.fileExtension)"
        let imageURL = baseDirectoryURL.appendingPathComponent(imageRelPath)
        let fm = FileManager.default

        if !fm.fileExists(atPath: imageURL.path) {
            try normalized.data.write(to: imageURL, options: .atomic)
        }

        let thumbRelPath = "thumbs/\(hash).jpg"
        let thumbURL = baseDirectoryURL.appendingPathComponent(thumbRelPath)
        var finalThumbRelPath: String? = thumbRelPath
        if !fm.fileExists(atPath: thumbURL.path) {
            if let thumbData = CompressionService.createThumbnail(from: normalized.data) {
                try? thumbData.write(to: thumbURL, options: .atomic)
            } else {
                finalThumbRelPath = nil
            }
        }

        let storedBytes = (try? fm.attributesOfItem(atPath: imageURL.path)[.size] as? Int) ?? normalized.data.count
        return StoredImageResult(
            contentHash: hash,
            imageRelPath: imageRelPath,
            thumbnailRelPath: finalThumbRelPath,
            storedBytes: storedBytes,
            originalBytes: rawData.count
        )
    }

    /// Re-compresses an existing stored image to compact HEIC/JPEG for aging archive.
    /// Returns the new relative path and byte count if space was saved.
    public func archiveImage(relativePath: String, contentHash: String) throws -> (newRelPath: String, newBytes: Int)? {
        let currentURL = url(forRelativePath: relativePath)
        guard let currentData = try? Data(contentsOf: currentURL) else {
            return nil
        }

        guard let compressed = CompressionService.compressImageForArchive(currentData),
              compressed.data.count < currentData.count else {
            return nil
        }

        let newRelPath = "images/\(contentHash)_arc.\(compressed.fileExtension)"
        let newURL = url(forRelativePath: newRelPath)
        try compressed.data.write(to: newURL, options: .atomic)
        return (newRelPath, compressed.data.count)
    }

    public func url(forRelativePath relativePath: String) -> URL {
        baseDirectoryURL.appendingPathComponent(relativePath)
    }

    public func loadData(forRelativePath relativePath: String) -> Data? {
        try? Data(contentsOf: url(forRelativePath: relativePath))
    }

    /// Removes any image or thumbnail files in `images/` and `thumbs/` not present in `referencedPaths`.
    @discardableResult
    public func cleanupOrphanFiles(keeping referencedPaths: Set<String>) -> Int {
        let fm = FileManager.default
        var removedCount = 0

        for (dirURL, prefix) in [(imagesDirectoryURL, "images/"), (thumbsDirectoryURL, "thumbs/")] {
            guard let files = try? fm.contentsOfDirectory(atPath: dirURL.path) else { continue }
            for fileName in files {
                let relPath = prefix + fileName
                if !referencedPaths.contains(relPath) {
                    let targetURL = dirURL.appendingPathComponent(fileName)
                    if (try? fm.removeItem(at: targetURL)) != nil {
                        removedCount += 1
                    }
                }
            }
        }
        return removedCount
    }

    public func totalDiskBytes() -> Int64 {
        let fm = FileManager.default
        var total: Int64 = 0
        for dirURL in [imagesDirectoryURL, thumbsDirectoryURL] {
            guard let files = try? fm.contentsOfDirectory(atPath: dirURL.path) else { continue }
            for fileName in files {
                let path = dirURL.appendingPathComponent(fileName).path
                if let size = (try? fm.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value {
                    total += size
                }
            }
        }
        return total
    }
}
