import Foundation

public enum ItemCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case text
    case code
    case url
    case email
    case color
    case json
    case image
    case file

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .text: return "Texto"
        case .code: return "Código"
        case .url: return "Enlaces"
        case .email: return "Email"
        case .color: return "Color"
        case .json: return "JSON"
        case .image: return "Imágenes"
        case .file: return "Archivos"
        }
    }

    public var systemImage: String {
        switch self {
        case .text: return "doc.text"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .url: return "link"
        case .email: return "envelope"
        case .color: return "paintpalette"
        case .json: return "curlybraces"
        case .image: return "photo"
        case .file: return "doc"
        }
    }

    public static func fromToken(_ raw: String) -> ItemCategory? {
        let normalized = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        switch normalized {
        case "texto", "text", "txt": return .text
        case "codigo", "code", "dev": return .code
        case "url", "link", "enlace", "enlaces", "web": return .url
        case "email", "correo", "mail": return .email
        case "color", "hex", "rgb": return .color
        case "json", "datos": return .json
        case "imagen", "imagenes", "image", "img", "foto", "captura": return .image
        case "archivo", "archivos", "file", "files": return .file
        default: return nil
        }
    }
}

public struct FavoriteGroup: Codable, Sendable, Identifiable, Equatable, Hashable {
    public let id: UUID
    public var name: String
    public var icon: String
    public var sortOrder: Int
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        icon: String = "folder",
        sortOrder: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.sortOrder = sortOrder
        self.createdAt = createdAt
    }

    public static let defaultGroupSpecs: [(name: String, icon: String, sortOrder: Int)] = [
        ("General", "star", 0),
        ("Trabajo", "briefcase", 1),
        ("Personal", "person", 2),
        ("Snippets", "chevron.left.forwardslash.chevron.right", 3)
    ]
}

public struct ClipboardItem: Codable, Sendable, Identifiable, Equatable {
    public let rowId: Int64
    public let id: UUID
    public let contentHash: String
    public let category: ItemCategory
    public let previewText: String
    public let contentText: String?
    public let isCompressed: Bool
    public let ocrText: String?
    public let imageRelPath: String?
    public let thumbnailRelPath: String?
    public let imageIsArchived: Bool
    public let byteSize: Int
    public let originalByteSize: Int
    public let sourceAppName: String?
    public let sourceAppBundleId: String?
    public let sourceURL: String?
    public let sourceWindowTitle: String?
    public let isFavorite: Bool
    public let favoriteGroupId: UUID?
    public let favoriteTitle: String?
    public let isSecret: Bool
    public let secretKind: String?
    public let expiresAt: Date?
    public let createdAt: Date
    public let lastCopiedAt: Date
    public let copyCount: Int

    public init(
        rowId: Int64 = 0,
        id: UUID = UUID(),
        contentHash: String,
        category: ItemCategory,
        previewText: String,
        contentText: String? = nil,
        isCompressed: Bool = false,
        ocrText: String? = nil,
        imageRelPath: String? = nil,
        thumbnailRelPath: String? = nil,
        imageIsArchived: Bool = false,
        byteSize: Int = 0,
        originalByteSize: Int = 0,
        sourceAppName: String? = nil,
        sourceAppBundleId: String? = nil,
        sourceURL: String? = nil,
        sourceWindowTitle: String? = nil,
        isFavorite: Bool = false,
        favoriteGroupId: UUID? = nil,
        favoriteTitle: String? = nil,
        isSecret: Bool = false,
        secretKind: String? = nil,
        expiresAt: Date? = nil,
        createdAt: Date = Date(),
        lastCopiedAt: Date = Date(),
        copyCount: Int = 1
    ) {
        self.rowId = rowId
        self.id = id
        self.contentHash = contentHash
        self.category = category
        self.previewText = previewText
        self.contentText = contentText
        self.isCompressed = isCompressed
        self.ocrText = ocrText
        self.imageRelPath = imageRelPath
        self.thumbnailRelPath = thumbnailRelPath
        self.imageIsArchived = imageIsArchived
        self.byteSize = byteSize
        self.originalByteSize = originalByteSize
        self.sourceAppName = sourceAppName
        self.sourceAppBundleId = sourceAppBundleId
        self.sourceURL = sourceURL
        self.sourceWindowTitle = sourceWindowTitle
        self.isFavorite = isFavorite
        self.favoriteGroupId = favoriteGroupId
        self.favoriteTitle = favoriteTitle
        self.isSecret = isSecret
        self.secretKind = secretKind
        self.expiresAt = expiresAt
        self.createdAt = createdAt
        self.lastCopiedAt = lastCopiedAt
        self.copyCount = copyCount
    }

    public var displayDomain: String? {
        guard let sourceURL, let url = URL(string: sourceURL), let host = url.host else {
            return nil
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public var hasOCRText: Bool {
        guard let ocrText else { return false }
        return !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct SourceAppInfo: Sendable, Identifiable, Equatable, Hashable {
    public let bundleId: String
    public let name: String

    public var id: String { bundleId }

    public init(bundleId: String, name: String) {
        self.bundleId = bundleId
        self.name = name
    }
}

public struct StorageStats: Sendable, Equatable {
    public let totalItems: Int
    public let favoriteItems: Int
    public let compressedItems: Int
    public let archivedImageItems: Int
    public let secretItems: Int
    public let databaseBytes: Int64
    public let imagesBytes: Int64
    public let savedBytesByCompression: Int64

    public init(
        totalItems: Int = 0,
        favoriteItems: Int = 0,
        compressedItems: Int = 0,
        archivedImageItems: Int = 0,
        secretItems: Int = 0,
        databaseBytes: Int64 = 0,
        imagesBytes: Int64 = 0,
        savedBytesByCompression: Int64 = 0
    ) {
        self.totalItems = totalItems
        self.favoriteItems = favoriteItems
        self.compressedItems = compressedItems
        self.archivedImageItems = archivedImageItems
        self.secretItems = secretItems
        self.databaseBytes = databaseBytes
        self.imagesBytes = imagesBytes
        self.savedBytesByCompression = savedBytesByCompression
    }

    public var totalDiskBytes: Int64 {
        databaseBytes + imagesBytes
    }
}

public struct MaintenanceSummary: Sendable, Equatable {
    public let expiredSecretsRemoved: Int
    public let textsCompressed: Int
    public let imagesArchived: Int
    public let oldItemsPruned: Int
    public let orphanImagesRemoved: Int

    public init(
        expiredSecretsRemoved: Int = 0,
        textsCompressed: Int = 0,
        imagesArchived: Int = 0,
        oldItemsPruned: Int = 0,
        orphanImagesRemoved: Int = 0
    ) {
        self.expiredSecretsRemoved = expiredSecretsRemoved
        self.textsCompressed = textsCompressed
        self.imagesArchived = imagesArchived
        self.oldItemsPruned = oldItemsPruned
        self.orphanImagesRemoved = orphanImagesRemoved
    }
}
