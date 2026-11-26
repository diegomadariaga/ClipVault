import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum CompressionError: Error, Sendable {
    case compressionFailed
    case decompressionFailed
    case invalidUTF8
}

public enum CompressionService: Sendable {
    public static func compressText(_ text: String) throws -> Data {
        guard let rawData = text.data(using: .utf8) else {
            throw CompressionError.invalidUTF8
        }
        do {
            let compressed = try (rawData as NSData).compressed(using: .lzfse)
            return compressed as Data
        } catch {
            throw CompressionError.compressionFailed
        }
    }

    public static func decompressText(_ compressedData: Data) throws -> String {
        do {
            let rawData = try (compressedData as NSData).decompressed(using: .lzfse) as Data
            guard let string = String(data: rawData, encoding: .utf8) else {
                throw CompressionError.invalidUTF8
            }
            return string
        } catch let error as CompressionError {
            throw error
        } catch {
            throw CompressionError.decompressionFailed
        }
    }

    /// Converts raw pasteboard image data (e.g., uncompressed TIFF) into PNG for efficient initial storage.
    public static func normalizeInitialImage(_ data: Data) -> (data: Data, fileExtension: String) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let typeId = CGImageSourceGetType(source) as String? else {
            return (data, "png")
        }

        if typeId == UTType.png.identifier {
            return (data, "png")
        }
        if typeId == UTType.jpeg.identifier {
            return (data, "jpg")
        }
        if typeId == UTType.heic.identifier {
            return (data, "heic")
        }

        // Convert TIFF/BMP/other heavy pasteboard formats to PNG
        if let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
           let pngData = encodeImage(cgImage, typeIdentifier: UTType.png.identifier, quality: nil) {
            return (pngData, "png")
        }

        return (data, "png")
    }

    /// Re-compresses older non-favorite images into compact HEIC (with JPEG fallback)
    /// to significantly reduce disk footprint over the 3-month retention window.
    public static func compressImageForArchive(
        _ imageData: Data,
        quality: CGFloat = 0.65,
        maxPixelDimension: Int = 2048
    ) -> (data: Data, fileExtension: String)? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else {
            return nil
        }

        let cgImage: CGImage?
        if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int,
           max(width, height) > maxPixelDimension {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelDimension,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        } else {
            cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        }

        guard let targetImage = cgImage else { return nil }

        if let heicData = encodeImage(targetImage, typeIdentifier: UTType.heic.identifier, quality: quality) {
            return (heicData, "heic")
        }
        if let jpegData = encodeImage(targetImage, typeIdentifier: UTType.jpeg.identifier, quality: quality) {
            return (jpegData, "jpg")
        }
        return nil
    }

    /// Generates a lightweight JPEG thumbnail for fast popover list scrolling.
    public static func createThumbnail(from imageData: Data, maxPixelSize: Int = 240, quality: CGFloat = 0.72) -> Data? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        guard let thumbImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return encodeImage(thumbImage, typeIdentifier: UTType.jpeg.identifier, quality: quality)
    }

    private static func encodeImage(_ image: CGImage, typeIdentifier: String, quality: CGFloat?) -> Data? {
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            mutableData,
            typeIdentifier as CFString,
            1,
            nil
        ) else {
            return nil
        }

        if let quality {
            let options: [CFString: Any] = [
                kCGImageDestinationLossyCompressionQuality: quality
            ]
            CGImageDestinationAddImage(destination, image, options as CFDictionary)
        } else {
            CGImageDestinationAddImage(destination, image, nil)
        }

        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }
}
