import AppKit
import ClipVaultCore
import Foundation
import Testing

@Suite("OCRService (Apple Vision) Integration Tests")
struct OCRServiceTests {
    @Test("Extracts text from rendered image via Apple Vision and indexes it in SQLite FTS5")
    func visionOCRAndFTS5Indexing() async throws {
        // Render a crisp high-contrast PNG containing known text
        let width = 720
        let height = 180
        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 48, weight: .bold),
            .foregroundColor: NSColor.black
        ]
        let text: NSString = "FACTURA CLIPVAULT 2026"
        text.draw(at: NSPoint(x: 40, y: 60), withAttributes: attrs)
        image.unlockFocus()

        let tiff = try #require(image.tiffRepresentation)
        let rep = try #require(NSBitmapImageRep(data: tiff))
        let pngData = try #require(rep.representation(using: .png, properties: [:]))

        let recognized = try #require(await OCRService.recognizeText(from: pngData))
        let upper = recognized.uppercased()
        #expect(upper.contains("FACTURA"))
        #expect(upper.contains("CLIPVAULT"))
        #expect(upper.contains("2026"))

        // Verify FTS5 indexing of OCR text allows searching the image by its text
        let db = try DatabaseManager(inMemory: true)
        let saved = try await db.saveItem(NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: pngData),
            category: .image,
            previewText: "Imagen",
            imageRelPath: "images/test.png",
            sourceAppName: "Preview",
            sourceAppBundleId: "com.apple.Preview"
        ))
        try await db.updateOCRText(for: saved.id, ocrText: recognized)

        let searchResults = try await db.fetchItems(filter: SearchFilter(query: "CLIPVAULT"))
        #expect(searchResults.count == 1)
        #expect(searchResults.first?.id == saved.id)
        #expect(searchResults.first?.hasOCRText == true)
    }
}
