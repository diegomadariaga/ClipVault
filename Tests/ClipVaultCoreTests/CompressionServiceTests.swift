import AppKit
import ClipVaultCore
import Foundation
import Testing

@Suite("Compression, Archiving & 90-Day Retention Tests")
struct CompressionServiceTests {
    @Test("LZFSE text compression roundtrip preserves exact UTF-8 string and reduces size")
    func lzfseRoundtrip() throws {
        let repeatedText = String(repeating: "ClipVault guarda tu historial de portapapeles 100% local en SQLite con FTS5.\n", count: 40)
        let compressed = try CompressionService.compressText(repeatedText)
        let decompressed = try CompressionService.decompressText(compressed)

        #expect(decompressed == repeatedText)
        #expect(compressed.count < Data(repeatedText.utf8).count)
    }

    @Test("Old texts compress with LZFSE, remain searchable in FTS5, and decompress transparently")
    func oldTextCompressionKeepsFTS5Search() async throws {
        let db = try DatabaseManager(inMemory: true)
        let now = Date()
        let tenDaysAgo = now.addingTimeInterval(-10 * 86_400)
        let longBody = "Arquitectura hexagonal en Swift: " + String(repeating: "patrón repositorio con SQLite WAL y compresión LZFSE. ", count: 30)

        let saved = try await db.saveItem(NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: longBody),
            category: .text,
            previewText: String(longBody.prefix(240)),
            contentText: longBody,
            byteSize: longBody.utf8.count,
            originalByteSize: longBody.utf8.count,
            sourceAppName: "Notes",
            sourceAppBundleId: "com.apple.Notes",
            createdAt: tenDaysAgo
        ))

        let compressedCount = try await db.compressOldTextItems(olderThanDays: 7, now: now)
        #expect(compressedCount == 1)

        // Raw column cleared, marked compressed, byteSize reduced
        let reloaded = try await db.fetchItem(byId: saved.id)
        #expect(reloaded?.isCompressed == true)
        #expect(reloaded?.contentText == nil)
        #expect((reloaded?.byteSize ?? Int.max) < longBody.utf8.count)

        // Still searchable via contentless FTS5!
        let ftsMatches = try await db.fetchItems(filter: SearchFilter(query: "hexagonal"), now: now)
        #expect(ftsMatches.count == 1)
        #expect(ftsMatches.first?.id == saved.id)

        // Transparently decompresses when copying
        let restored = try await db.resolveFullText(for: saved.id)
        #expect(restored == longBody)
    }

    @Test("90-day retention prunes old non-favorites while protecting favorites")
    func retentionProtectsFavorites() async throws {
        let db = try DatabaseManager(inMemory: true)
        let now = Date()
        let hundredDaysAgo = now.addingTimeInterval(-100 * 86_400)

        let oldRegular = try await db.saveItem(NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: "dato viejo temporal"),
            category: .text,
            previewText: "dato viejo temporal",
            contentText: "dato viejo temporal",
            createdAt: hundredDaysAgo
        ))

        let oldFav = try await db.saveItem(NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: "favorito eterno"),
            category: .text,
            previewText: "favorito eterno",
            contentText: "favorito eterno",
            createdAt: hundredDaysAgo
        ))
        try await db.setFavorite(itemId: oldFav.id, isFavorite: true)

        let pruned = try await db.pruneOldItems(olderThanDays: 90, now: now)
        #expect(pruned == 1)

        #expect(try await db.fetchItem(byId: oldRegular.id) == nil)
        #expect(try await db.fetchItem(byId: oldFav.id) != nil)
    }

    @Test("ImageStore saves deduplicated PNG + thumbnail and archives old image to compact HEIC/JPEG")
    func imageStoreAndArchiving() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ClipVaultImgTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = try ImageStore(baseDirectoryURL: tempDir)

        // Render a 800x600 photo-like smooth gradient + fine noise bitmap as PNG
        let width = 800
        let height = 600
        var pixels = [UInt8](repeating: 255, count: width * height * 4)
        var seed: UInt32 = 0x12345678
        for y in 0..<height {
            for x in 0..<width {
                seed = seed &* 1664525 &+ 1013904223
                let noise = Int((seed >> 24) & 0x0F)
                let offset = (y * width + x) * 4
                pixels[offset] = UInt8(min(255, (x * 255) / width + noise))
                pixels[offset + 1] = UInt8(min(255, (y * 255) / height + noise))
                pixels[offset + 2] = UInt8(min(255, ((x + y) * 128) / (width + height) + noise))
                pixels[offset + 3] = 255
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let cgImage: CGImage = try pixels.withUnsafeMutableBytes { buf in
            let ctx = try #require(CGContext(
                data: buf.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            return try #require(ctx.makeImage())
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let pngData = try #require(rep.representation(using: .png, properties: [:]))

        let stored = try store.saveImage(rawData: pngData)
        #expect(stored.thumbnailRelPath != nil)
        #expect(FileManager.default.fileExists(atPath: store.url(forRelativePath: stored.imageRelPath).path))

        let archived = try store.archiveImage(relativePath: stored.imageRelPath, contentHash: stored.contentHash)
        #expect(archived != nil)
        #expect((archived?.newBytes ?? Int.max) < stored.storedBytes)
    }
}
