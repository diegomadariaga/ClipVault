import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum DatabaseError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case executionFailed(String)
    case notFound

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "No se pudo abrir SQLite: \(msg)"
        case .prepareFailed(let msg): return "Error preparando consulta SQLite: \(msg)"
        case .stepFailed(let msg): return "Error ejecutando paso SQLite: \(msg)"
        case .executionFailed(let msg): return "Error ejecutando SQL: \(msg)"
        case .notFound: return "Elemento no encontrado"
        }
    }
}

public struct NewClipboardRecord: Sendable {
    public let contentHash: String
    public let category: ItemCategory
    public let previewText: String
    public let contentText: String?
    public let ocrText: String?
    public let imageRelPath: String?
    public let thumbnailRelPath: String?
    public let byteSize: Int
    public let originalByteSize: Int
    public let sourceAppName: String?
    public let sourceAppBundleId: String?
    public let sourceURL: String?
    public let sourceWindowTitle: String?
    public let isSecret: Bool
    public let secretKind: String?
    public let expiresAt: Date?
    public let createdAt: Date

    public init(
        contentHash: String,
        category: ItemCategory,
        previewText: String,
        contentText: String? = nil,
        ocrText: String? = nil,
        imageRelPath: String? = nil,
        thumbnailRelPath: String? = nil,
        byteSize: Int = 0,
        originalByteSize: Int = 0,
        sourceAppName: String? = nil,
        sourceAppBundleId: String? = nil,
        sourceURL: String? = nil,
        sourceWindowTitle: String? = nil,
        isSecret: Bool = false,
        secretKind: String? = nil,
        expiresAt: Date? = nil,
        createdAt: Date = Date()
    ) {
        self.contentHash = contentHash
        self.category = category
        self.previewText = previewText
        self.contentText = contentText
        self.ocrText = ocrText
        self.imageRelPath = imageRelPath
        self.thumbnailRelPath = thumbnailRelPath
        self.byteSize = byteSize
        self.originalByteSize = originalByteSize
        self.sourceAppName = sourceAppName
        self.sourceAppBundleId = sourceAppBundleId
        self.sourceURL = sourceURL
        self.sourceWindowTitle = sourceWindowTitle
        self.isSecret = isSecret
        self.secretKind = secretKind
        self.expiresAt = expiresAt
        self.createdAt = createdAt
    }
}

public struct ArchivableImageItem: Sendable {
    public let id: UUID
    public let contentHash: String
    public let imageRelPath: String
}

private final class SQLiteHandle: @unchecked Sendable {
    var pointer: OpaquePointer?

    init() {}

    deinit {
        if let pointer {
            sqlite3_close_v2(pointer)
        }
    }
}

public actor DatabaseManager {
    private let handle = SQLiteHandle()
    private var db: OpaquePointer? { handle.pointer }
    public let databasePath: String

    public init(databaseURL: URL) throws {
        let dir = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.databasePath = databaseURL.path
        try Self.openAndConfigure(path: databaseURL.path, db: &handle.pointer)
        try Self.createSchema(db: handle.pointer)
        try Self.seedDefaultGroupsIfNeeded(db: handle.pointer)
    }

    public init(inMemory: Bool = true) throws {
        self.databasePath = ":memory:"
        try Self.openAndConfigure(path: ":memory:", db: &handle.pointer)
        try Self.createSchema(db: handle.pointer)
        try Self.seedDefaultGroupsIfNeeded(db: handle.pointer)
    }

    // MARK: - Setup & Schema

    private static func openAndConfigure(path: String, db: inout OpaquePointer?) throws {
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown error"
            throw DatabaseError.openFailed(msg)
        }

        let pragmas = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA auto_vacuum = INCREMENTAL;
        PRAGMA cache_size = -2000;
        PRAGMA foreign_keys = ON;
        PRAGMA busy_timeout = 5000;
        """
        try executeStatic(sql: pragmas, db: db)
    }

    private static func createSchema(db: OpaquePointer?) throws {
        let schemaSQL = """
        CREATE TABLE IF NOT EXISTS app_metadata (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS favorite_groups (
            id TEXT PRIMARY KEY,
            name TEXT UNIQUE NOT NULL,
            icon TEXT NOT NULL DEFAULT 'folder',
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS clipboard_items (
            rowid INTEGER PRIMARY KEY AUTOINCREMENT,
            id TEXT UNIQUE NOT NULL,
            content_hash TEXT NOT NULL,
            item_type TEXT NOT NULL,
            preview_text TEXT NOT NULL DEFAULT '',
            content_text TEXT,
            compressed_content BLOB,
            is_compressed INTEGER NOT NULL DEFAULT 0,
            ocr_text TEXT,
            image_rel_path TEXT,
            thumbnail_rel_path TEXT,
            image_is_archived INTEGER NOT NULL DEFAULT 0,
            byte_size INTEGER NOT NULL DEFAULT 0,
            original_byte_size INTEGER NOT NULL DEFAULT 0,
            source_app_name TEXT,
            source_app_bundle_id TEXT,
            source_url TEXT,
            source_window_title TEXT,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            favorite_group_id TEXT REFERENCES favorite_groups(id) ON DELETE SET NULL,
            favorite_title TEXT,
            is_secret INTEGER NOT NULL DEFAULT 0,
            secret_kind TEXT,
            expires_at REAL,
            created_at REAL NOT NULL,
            last_copied_at REAL NOT NULL,
            copy_count INTEGER NOT NULL DEFAULT 1
        );

        CREATE INDEX IF NOT EXISTS idx_items_dedup
            ON clipboard_items(content_hash, COALESCE(source_app_bundle_id, ''), COALESCE(source_url, ''));
        CREATE INDEX IF NOT EXISTS idx_items_last_copied ON clipboard_items(last_copied_at DESC);
        CREATE INDEX IF NOT EXISTS idx_items_type_date ON clipboard_items(item_type, last_copied_at DESC);
        CREATE INDEX IF NOT EXISTS idx_items_app_date ON clipboard_items(source_app_bundle_id, last_copied_at DESC);
        CREATE INDEX IF NOT EXISTS idx_items_favorite ON clipboard_items(is_favorite, favorite_group_id, last_copied_at DESC);
        CREATE INDEX IF NOT EXISTS idx_items_expires ON clipboard_items(expires_at) WHERE expires_at IS NOT NULL;

        CREATE VIRTUAL TABLE IF NOT EXISTS clipboard_fts USING fts5(
            searchable_text,
            source_app_name,
            source_url,
            source_window_title,
            favorite_title,
            content='',
            contentless_delete=1,
            tokenize='unicode61 remove_diacritics 2'
        );
        """
        try executeStatic(sql: schemaSQL, db: db)
    }

    private static func seedDefaultGroupsIfNeeded(db: OpaquePointer?) throws {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT value FROM app_metadata WHERE key = 'seeded_default_groups';", -1, &stmt, nil) == SQLITE_OK else {
            return
        }
        if sqlite3_step(stmt) == SQLITE_ROW {
            return
        }

        let now = Date().timeIntervalSince1970
        for spec in FavoriteGroup.defaultGroupSpecs {
            var insertStmt: OpaquePointer?
            defer { sqlite3_finalize(insertStmt) }
            let sql = "INSERT OR IGNORE INTO favorite_groups (id, name, icon, sort_order, created_at) VALUES (?, ?, ?, ?, ?);"
            if sqlite3_prepare_v2(db, sql, -1, &insertStmt, nil) == SQLITE_OK {
                bindText(insertStmt, index: 1, value: UUID().uuidString)
                bindText(insertStmt, index: 2, value: spec.name)
                bindText(insertStmt, index: 3, value: spec.icon)
                sqlite3_bind_int(insertStmt, 4, Int32(spec.sortOrder))
                sqlite3_bind_double(insertStmt, 5, now)
                sqlite3_step(insertStmt)
            }
        }
        try executeStatic(sql: "INSERT OR REPLACE INTO app_metadata (key, value) VALUES ('seeded_default_groups', '1');", db: db)
    }

    // MARK: - Save & Deduplicate (by content_hash + source_app_bundle_id + source_url)

    @discardableResult
    public func saveItem(_ record: NewClipboardRecord) throws -> ClipboardItem {
        // Check context-aware duplicate: same content_hash AND same app AND same URL
        if let existing = try findContextDuplicate(
            contentHash: record.contentHash,
            bundleId: record.sourceAppBundleId,
            sourceURL: record.sourceURL
        ) {
            let nowTS = record.createdAt.timeIntervalSince1970
            let newExpiresAt = record.expiresAt?.timeIntervalSince1970
            let sql = """
            UPDATE clipboard_items
            SET last_copied_at = ?,
                copy_count = copy_count + 1,
                source_window_title = COALESCE(?, source_window_title),
                expires_at = COALESCE(?, expires_at)
            WHERE id = ?;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_double(stmt, 1, nowTS)
            Self.bindOptionalText(stmt, index: 2, value: record.sourceWindowTitle)
            if let newExpiresAt {
                sqlite3_bind_double(stmt, 3, newExpiresAt)
            } else {
                sqlite3_bind_null(stmt, 3)
            }
            Self.bindText(stmt, index: 4, value: existing.id.uuidString)
            try stepDone(stmt)
            return try fetchItem(byId: existing.id) ?? existing
        }

        let itemId = UUID()
        let createdTS = record.createdAt.timeIntervalSince1970
        let insertSQL = """
        INSERT INTO clipboard_items (
            id, content_hash, item_type, preview_text, content_text,
            compressed_content, is_compressed, ocr_text, image_rel_path, thumbnail_rel_path,
            image_is_archived, byte_size, original_byte_size,
            source_app_name, source_app_bundle_id, source_url, source_window_title,
            is_favorite, favorite_group_id, favorite_title,
            is_secret, secret_kind, expires_at, created_at, last_copied_at, copy_count
        ) VALUES (?, ?, ?, ?, ?, NULL, 0, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?, 0, NULL, NULL, ?, ?, ?, ?, ?, 1);
        """
        let stmt = try prepare(insertSQL)
        defer { sqlite3_finalize(stmt) }

        Self.bindText(stmt, index: 1, value: itemId.uuidString)
        Self.bindText(stmt, index: 2, value: record.contentHash)
        Self.bindText(stmt, index: 3, value: record.category.rawValue)
        Self.bindText(stmt, index: 4, value: record.previewText)
        Self.bindOptionalText(stmt, index: 5, value: record.contentText)
        Self.bindOptionalText(stmt, index: 6, value: record.ocrText)
        Self.bindOptionalText(stmt, index: 7, value: record.imageRelPath)
        Self.bindOptionalText(stmt, index: 8, value: record.thumbnailRelPath)
        sqlite3_bind_int(stmt, 9, Int32(record.byteSize))
        sqlite3_bind_int(stmt, 10, Int32(record.originalByteSize))
        Self.bindOptionalText(stmt, index: 11, value: record.sourceAppName)
        Self.bindOptionalText(stmt, index: 12, value: record.sourceAppBundleId)
        Self.bindOptionalText(stmt, index: 13, value: record.sourceURL)
        Self.bindOptionalText(stmt, index: 14, value: record.sourceWindowTitle)
        sqlite3_bind_int(stmt, 15, record.isSecret ? 1 : 0)
        Self.bindOptionalText(stmt, index: 16, value: record.secretKind)
        if let expiresAt = record.expiresAt {
            sqlite3_bind_double(stmt, 17, expiresAt.timeIntervalSince1970)
        } else {
            sqlite3_bind_null(stmt, 17)
        }
        sqlite3_bind_double(stmt, 18, createdTS)
        sqlite3_bind_double(stmt, 19, createdTS)

        try stepDone(stmt)
        let rowId = sqlite3_last_insert_rowid(db)

        // Never index secret content in FTS5!
        let searchableText: String
        if record.isSecret {
            searchableText = record.secretKind ?? ""
        } else {
            searchableText = [record.contentText, record.ocrText]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
        }

        try insertFTSRow(
            rowId: rowId,
            searchableText: searchableText,
            sourceAppName: record.sourceAppName ?? "",
            sourceURL: record.sourceURL ?? "",
            sourceWindowTitle: record.sourceWindowTitle ?? "",
            favoriteTitle: ""
        )

        return try fetchItem(byId: itemId)!
    }

    private func findContextDuplicate(contentHash: String, bundleId: String?, sourceURL: String?) throws -> ClipboardItem? {
        let sql = """
        SELECT \(Self.itemColumns)
        FROM clipboard_items
        WHERE content_hash = ?
          AND COALESCE(source_app_bundle_id, '') = ?
          AND COALESCE(source_url, '') = ?
        LIMIT 1;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: contentHash)
        Self.bindText(stmt, index: 2, value: bundleId ?? "")
        Self.bindText(stmt, index: 3, value: sourceURL ?? "")

        if sqlite3_step(stmt) == SQLITE_ROW {
            return Self.readItem(from: stmt)
        }
        return nil
    }

    // MARK: - Search & Fetch

    public func fetchItems(filter: SearchFilter = SearchFilter(), now: Date = Date()) throws -> [ClipboardItem] {
        let resolved = filter.resolvedWithInlineTokens()
        var conditions: [String] = ["(expires_at IS NULL OR expires_at > ?)"]
        var bindings: [SQLBinding] = [.double(now.timeIntervalSince1970)]

        let ftsQuery = Self.buildFTSQuery(from: resolved.query)
        if let ftsQuery {
            conditions.append("rowid IN (SELECT rowid FROM clipboard_fts WHERE clipboard_fts MATCH ?)")
            bindings.append(.text(ftsQuery))
        }

        if let category = resolved.category {
            conditions.append("item_type = ?")
            bindings.append(.text(category.rawValue))
        }

        if let bundleId = resolved.sourceAppBundleId, !bundleId.isEmpty {
            conditions.append("source_app_bundle_id = ?")
            bindings.append(.text(bundleId))
        }

        if let appQuery = resolved.sourceAppQuery, !appQuery.isEmpty {
            conditions.append("(LOWER(COALESCE(source_app_name, '')) LIKE ? OR LOWER(COALESCE(source_app_bundle_id, '')) LIKE ?)")
            let pattern = "%\(appQuery.lowercased())%"
            bindings.append(.text(pattern))
            bindings.append(.text(pattern))
        }

        let bounds = resolved.dateRange.bounds(relativeTo: now)
        if let start = bounds.start {
            conditions.append("last_copied_at >= ?")
            bindings.append(.double(start.timeIntervalSince1970))
        }
        if let end = bounds.end {
            conditions.append("last_copied_at < ?")
            bindings.append(.double(end.timeIntervalSince1970))
        }

        if resolved.onlyFavorites {
            conditions.append("is_favorite = 1")
        }

        if let groupId = resolved.favoriteGroupId {
            conditions.append("favorite_group_id = ?")
            bindings.append(.text(groupId.uuidString))
        }

        let sql = """
        SELECT \(Self.itemColumns)
        FROM clipboard_items
        WHERE \(conditions.joined(separator: " AND "))
        ORDER BY last_copied_at DESC
        LIMIT ? OFFSET ?;
        """

        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        var idx: Int32 = 1
        for binding in bindings {
            binding.bind(to: stmt, index: idx)
            idx += 1
        }
        sqlite3_bind_int(stmt, idx, Int32(resolved.limit))
        sqlite3_bind_int(stmt, idx + 1, Int32(resolved.offset))

        var items: [ClipboardItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            items.append(Self.readItem(from: stmt))
        }
        return items
    }

    public func fetchItem(byId id: UUID) throws -> ClipboardItem? {
        let sql = "SELECT \(Self.itemColumns) FROM clipboard_items WHERE id = ? LIMIT 1;"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: id.uuidString)
        if sqlite3_step(stmt) == SQLITE_ROW {
            return Self.readItem(from: stmt)
        }
        return nil
    }

    /// Resolves the full text of an item, transparently decompressing LZFSE payload if compressed.
    public func resolveFullText(for id: UUID) throws -> String? {
        let sql = "SELECT content_text, compressed_content, is_compressed FROM clipboard_items WHERE id = ? LIMIT 1;"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: id.uuidString)
        guard sqlite3_step(stmt) == SQLITE_ROW else {
            return nil
        }

        let isCompressed = sqlite3_column_int(stmt, 2) != 0
        if !isCompressed {
            return Self.readOptionalText(stmt, column: 0)
        }

        if let blobPtr = sqlite3_column_blob(stmt, 1) {
            let byteCount = Int(sqlite3_column_bytes(stmt, 1))
            let data = Data(bytes: blobPtr, count: byteCount)
            return try CompressionService.decompressText(data)
        }
        return Self.readOptionalText(stmt, column: 0)
    }

    public func listDistinctSourceApps() throws -> [SourceAppInfo] {
        let sql = """
        SELECT DISTINCT source_app_bundle_id, source_app_name
        FROM clipboard_items
        WHERE source_app_bundle_id IS NOT NULL AND source_app_name IS NOT NULL
        ORDER BY LOWER(source_app_name) ASC;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var apps: [SourceAppInfo] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let bundleId = Self.readOptionalText(stmt, column: 0),
               let name = Self.readOptionalText(stmt, column: 1) {
                apps.append(SourceAppInfo(bundleId: bundleId, name: name))
            }
        }
        return apps
    }

    // MARK: - OCR Indexing

    public func updateOCRText(for id: UUID, ocrText: String) throws {
        guard let item = try fetchItem(byId: id) else { return }
        let cleaned = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        let newPreview: String
        if item.previewText.isEmpty || item.previewText == "Imagen" {
            newPreview = String(cleaned.prefix(240))
        } else {
            newPreview = item.previewText
        }

        let sql = "UPDATE clipboard_items SET ocr_text = ?, preview_text = ? WHERE id = ?;"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: cleaned)
        Self.bindText(stmt, index: 2, value: newPreview)
        Self.bindText(stmt, index: 3, value: id.uuidString)
        try stepDone(stmt)

        try refreshFTSRow(for: item, overrideOCR: cleaned)
    }

    // MARK: - Favorites & Favorite Groups

    public func fetchFavoriteGroups() throws -> [FavoriteGroup] {
        let sql = "SELECT id, name, icon, sort_order, created_at FROM favorite_groups ORDER BY sort_order ASC, LOWER(name) ASC;"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        var groups: [FavoriteGroup] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let idStr = Self.readOptionalText(stmt, column: 0),
                  let uuid = UUID(uuidString: idStr),
                  let name = Self.readOptionalText(stmt, column: 1),
                  let icon = Self.readOptionalText(stmt, column: 2) else { continue }
            let sortOrder = Int(sqlite3_column_int(stmt, 3))
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4))
            groups.append(FavoriteGroup(id: uuid, name: name, icon: icon, sortOrder: sortOrder, createdAt: createdAt))
        }
        return groups
    }

    @discardableResult
    public func createFavoriteGroup(name: String, icon: String = "folder") throws -> FavoriteGroup {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let groups = try fetchFavoriteGroups()
        let nextOrder = (groups.map(\.sortOrder).max() ?? -1) + 1
        let group = FavoriteGroup(id: UUID(), name: trimmed, icon: icon, sortOrder: nextOrder, createdAt: Date())

        let sql = "INSERT INTO favorite_groups (id, name, icon, sort_order, created_at) VALUES (?, ?, ?, ?, ?);"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: group.id.uuidString)
        Self.bindText(stmt, index: 2, value: group.name)
        Self.bindText(stmt, index: 3, value: group.icon)
        sqlite3_bind_int(stmt, 4, Int32(group.sortOrder))
        sqlite3_bind_double(stmt, 5, group.createdAt.timeIntervalSince1970)
        try stepDone(stmt)
        return group
    }

    public func renameFavoriteGroup(id: UUID, name: String, icon: String? = nil) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let sql = icon != nil
            ? "UPDATE favorite_groups SET name = ?, icon = ? WHERE id = ?;"
            : "UPDATE favorite_groups SET name = ? WHERE id = ?;"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: trimmed)
        if let icon {
            Self.bindText(stmt, index: 2, value: icon)
            Self.bindText(stmt, index: 3, value: id.uuidString)
        } else {
            Self.bindText(stmt, index: 2, value: id.uuidString)
        }
        try stepDone(stmt)
    }

    public func deleteFavoriteGroup(id: UUID) throws {
        let sql = "DELETE FROM favorite_groups WHERE id = ?;"
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: id.uuidString)
        try stepDone(stmt)
    }

    public func setFavorite(
        itemId: UUID,
        isFavorite: Bool,
        groupId: UUID? = nil,
        title: String? = nil
    ) throws {
        guard let item = try fetchItem(byId: itemId) else { return }

        var resolvedGroupId = groupId
        if isFavorite && resolvedGroupId == nil {
            resolvedGroupId = try item.favoriteGroupId ?? fetchFavoriteGroups().first?.id
        }
        if !isFavorite {
            resolvedGroupId = nil
        }

        let cleanedTitle = isFavorite ? title?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        let finalTitle = (cleanedTitle?.isEmpty == true) ? nil : cleanedTitle

        let sql = """
        UPDATE clipboard_items
        SET is_favorite = ?,
            favorite_group_id = ?,
            favorite_title = ?
        WHERE id = ?;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, isFavorite ? 1 : 0)
        Self.bindOptionalText(stmt, index: 2, value: resolvedGroupId?.uuidString)
        Self.bindOptionalText(stmt, index: 3, value: finalTitle)
        Self.bindText(stmt, index: 4, value: itemId.uuidString)
        try stepDone(stmt)

        try refreshFTSRow(for: item, overrideFavoriteTitle: finalTitle ?? "")
    }

    @discardableResult
    public func createManualFavorite(
        title: String?,
        content: String,
        category: ItemCategory,
        groupId: UUID?
    ) throws -> ClipboardItem {
        let bytes = Data(content.utf8).count
        let hash = ImageStore.sha256Hex(of: content)
        let preview = String(content.prefix(240))
        let record = NewClipboardRecord(
            contentHash: hash,
            category: category,
            previewText: preview,
            contentText: content,
            byteSize: bytes,
            originalByteSize: bytes,
            sourceAppName: "ClipVault",
            sourceAppBundleId: "com.herramientasmacos.clipvault"
        )
        let saved = try saveItem(record)
        try setFavorite(itemId: saved.id, isFavorite: true, groupId: groupId, title: title)
        return try fetchItem(byId: saved.id) ?? saved
    }

    // MARK: - Deletion & Cleanup

    public func deleteItem(id: UUID) throws {
        guard let item = try fetchItem(byId: id) else { return }
        try deleteFTSRow(rowId: item.rowId)
        let stmt = try prepare("DELETE FROM clipboard_items WHERE id = ?;")
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: id.uuidString)
        try stepDone(stmt)
    }

    public func clearNonFavoriteHistory() throws -> Int {
        let selectStmt = try prepare("SELECT rowid FROM clipboard_items WHERE is_favorite = 0;")
        defer { sqlite3_finalize(selectStmt) }
        var rowIds: [Int64] = []
        while sqlite3_step(selectStmt) == SQLITE_ROW {
            rowIds.append(sqlite3_column_int64(selectStmt, 0))
        }

        for rowId in rowIds {
            try deleteFTSRow(rowId: rowId)
        }

        let deleteStmt = try prepare("DELETE FROM clipboard_items WHERE is_favorite = 0;")
        defer { sqlite3_finalize(deleteStmt) }
        try stepDone(deleteStmt)
        return rowIds.count
    }

    // MARK: - Maintenance (Secrets, Compression, Pruning)

    @discardableResult
    public func purgeExpiredSecrets(now: Date = Date()) throws -> Int {
        let nowTS = now.timeIntervalSince1970
        let selectStmt = try prepare("SELECT rowid FROM clipboard_items WHERE expires_at IS NOT NULL AND expires_at <= ?;")
        defer { sqlite3_finalize(selectStmt) }
        sqlite3_bind_double(selectStmt, 1, nowTS)

        var expiredRowIds: [Int64] = []
        while sqlite3_step(selectStmt) == SQLITE_ROW {
            expiredRowIds.append(sqlite3_column_int64(selectStmt, 0))
        }

        guard !expiredRowIds.isEmpty else { return 0 }

        for rowId in expiredRowIds {
            try deleteFTSRow(rowId: rowId)
        }

        let deleteStmt = try prepare("DELETE FROM clipboard_items WHERE expires_at IS NOT NULL AND expires_at <= ?;")
        defer { sqlite3_finalize(deleteStmt) }
        sqlite3_bind_double(deleteStmt, 1, nowTS)
        try stepDone(deleteStmt)
        return expiredRowIds.count
    }

    /// Compresses raw text entries older than `olderThanDays` with LZFSE while preserving their FTS5 index.
    @discardableResult
    public func compressOldTextItems(olderThanDays: Int, now: Date = Date()) throws -> Int {
        let cutoff = now.addingTimeInterval(-TimeInterval(olderThanDays) * 86_400).timeIntervalSince1970
        let selectSQL = """
        SELECT id, content_text
        FROM clipboard_items
        WHERE is_compressed = 0
          AND content_text IS NOT NULL
          AND length(content_text) >= 128
          AND last_copied_at < ?;
        """
        let stmt = try prepare(selectSQL)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, cutoff)

        var candidates: [(id: String, text: String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let id = Self.readOptionalText(stmt, column: 0),
               let text = Self.readOptionalText(stmt, column: 1) {
                candidates.append((id, text))
            }
        }

        var compressedCount = 0
        for candidate in candidates {
            let rawBytes = Data(candidate.text.utf8).count
            guard let compressedData = try? CompressionService.compressText(candidate.text),
                  compressedData.count < rawBytes else {
                continue
            }

            let updateSQL = """
            UPDATE clipboard_items
            SET content_text = NULL,
                compressed_content = ?,
                is_compressed = 1,
                byte_size = ?
            WHERE id = ?;
            """
            let updateStmt = try prepare(updateSQL)
            defer { sqlite3_finalize(updateStmt) }
            _ = compressedData.withUnsafeBytes { rawBuf in
                sqlite3_bind_blob(updateStmt, 1, rawBuf.baseAddress, Int32(compressedData.count), SQLITE_TRANSIENT)
            }
            sqlite3_bind_int(updateStmt, 2, Int32(compressedData.count))
            Self.bindText(updateStmt, index: 3, value: candidate.id)
            try stepDone(updateStmt)
            compressedCount += 1
        }

        return compressedCount
    }

    /// Fetches non-favorite images older than `olderThanDays` that have not been archived yet.
    public func fetchArchivableImages(olderThanDays: Int, now: Date = Date()) throws -> [ArchivableImageItem] {
        let cutoff = now.addingTimeInterval(-TimeInterval(olderThanDays) * 86_400).timeIntervalSince1970
        let sql = """
        SELECT id, content_hash, image_rel_path
        FROM clipboard_items
        WHERE item_type = 'image'
          AND is_favorite = 0
          AND image_is_archived = 0
          AND image_rel_path IS NOT NULL
          AND last_copied_at < ?;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, cutoff)

        var items: [ArchivableImageItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let idStr = Self.readOptionalText(stmt, column: 0),
               let uuid = UUID(uuidString: idStr),
               let hash = Self.readOptionalText(stmt, column: 1),
               let relPath = Self.readOptionalText(stmt, column: 2) {
                items.append(ArchivableImageItem(id: uuid, contentHash: hash, imageRelPath: relPath))
            }
        }
        return items
    }

    public func markImageArchived(id: UUID, newImageRelPath: String, newByteSize: Int) throws {
        let sql = """
        UPDATE clipboard_items
        SET image_rel_path = ?,
            image_is_archived = 1,
            byte_size = ?
        WHERE id = ?;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        Self.bindText(stmt, index: 1, value: newImageRelPath)
        sqlite3_bind_int(stmt, 2, Int32(newByteSize))
        Self.bindText(stmt, index: 3, value: id.uuidString)
        try stepDone(stmt)
    }

    /// Purges non-favorite items older than `olderThanDays` (default 90 days). Favorites are always preserved.
    @discardableResult
    public func pruneOldItems(olderThanDays: Int, now: Date = Date()) throws -> Int {
        let cutoff = now.addingTimeInterval(-TimeInterval(olderThanDays) * 86_400).timeIntervalSince1970
        let selectStmt = try prepare("SELECT rowid FROM clipboard_items WHERE is_favorite = 0 AND last_copied_at < ?;")
        defer { sqlite3_finalize(selectStmt) }
        sqlite3_bind_double(selectStmt, 1, cutoff)

        var oldRowIds: [Int64] = []
        while sqlite3_step(selectStmt) == SQLITE_ROW {
            oldRowIds.append(sqlite3_column_int64(selectStmt, 0))
        }

        guard !oldRowIds.isEmpty else { return 0 }

        for rowId in oldRowIds {
            try deleteFTSRow(rowId: rowId)
        }

        let deleteStmt = try prepare("DELETE FROM clipboard_items WHERE is_favorite = 0 AND last_copied_at < ?;")
        defer { sqlite3_finalize(deleteStmt) }
        sqlite3_bind_double(deleteStmt, 1, cutoff)
        try stepDone(deleteStmt)
        return oldRowIds.count
    }

    public func allReferencedMediaPaths() throws -> Set<String> {
        let stmt = try prepare("SELECT image_rel_path, thumbnail_rel_path FROM clipboard_items WHERE image_rel_path IS NOT NULL OR thumbnail_rel_path IS NOT NULL;")
        defer { sqlite3_finalize(stmt) }
        var paths = Set<String>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let img = Self.readOptionalText(stmt, column: 0) { paths.insert(img) }
            if let thumb = Self.readOptionalText(stmt, column: 1) { paths.insert(thumb) }
        }
        return paths
    }

    public func incrementalVacuum() throws {
        try Self.executeStatic(sql: "PRAGMA incremental_vacuum; PRAGMA wal_checkpoint(TRUNCATE);", db: db)
    }

    public func storageStats(imagesDiskBytes: Int64 = 0) throws -> StorageStats {
        let sql = """
        SELECT
            COUNT(*),
            COALESCE(SUM(CASE WHEN is_favorite = 1 THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN is_compressed = 1 THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN image_is_archived = 1 THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN is_secret = 1 THEN 1 ELSE 0 END), 0),
            COALESCE(SUM(CASE WHEN original_byte_size > byte_size THEN original_byte_size - byte_size ELSE 0 END), 0)
        FROM clipboard_items;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }

        var total = 0, favs = 0, compressed = 0, archivedImages = 0, secrets = 0
        var savedBytes: Int64 = 0
        if sqlite3_step(stmt) == SQLITE_ROW {
            total = Int(sqlite3_column_int(stmt, 0))
            favs = Int(sqlite3_column_int(stmt, 1))
            compressed = Int(sqlite3_column_int(stmt, 2))
            archivedImages = Int(sqlite3_column_int(stmt, 3))
            secrets = Int(sqlite3_column_int(stmt, 4))
            savedBytes = sqlite3_column_int64(stmt, 5)
        }

        var dbBytes: Int64 = 0
        if databasePath != ":memory:" {
            let fm = FileManager.default
            for suffix in ["", "-wal", "-shm"] {
                if let size = (try? fm.attributesOfItem(atPath: databasePath + suffix)[.size] as? NSNumber)?.int64Value {
                    dbBytes += size
                }
            }
        }

        return StorageStats(
            totalItems: total,
            favoriteItems: favs,
            compressedItems: compressed,
            archivedImageItems: archivedImages,
            secretItems: secrets,
            databaseBytes: dbBytes,
            imagesBytes: imagesDiskBytes,
            savedBytesByCompression: savedBytes
        )
    }

    // MARK: - FTS5 Helpers

    private func insertFTSRow(
        rowId: Int64,
        searchableText: String,
        sourceAppName: String,
        sourceURL: String,
        sourceWindowTitle: String,
        favoriteTitle: String
    ) throws {
        let sql = """
        INSERT INTO clipboard_fts (rowid, searchable_text, source_app_name, source_url, source_window_title, favorite_title)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, rowId)
        Self.bindText(stmt, index: 2, value: searchableText)
        Self.bindText(stmt, index: 3, value: sourceAppName)
        Self.bindText(stmt, index: 4, value: sourceURL)
        Self.bindText(stmt, index: 5, value: sourceWindowTitle)
        Self.bindText(stmt, index: 6, value: favoriteTitle)
        try stepDone(stmt)
    }

    private func deleteFTSRow(rowId: Int64) throws {
        let stmt = try prepare("DELETE FROM clipboard_fts WHERE rowid = ?;")
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, rowId)
        try stepDone(stmt)
    }

    private func refreshFTSRow(
        for item: ClipboardItem,
        overrideOCR: String? = nil,
        overrideFavoriteTitle: String? = nil
    ) throws {
        try deleteFTSRow(rowId: item.rowId)
        let fullText = item.isSecret ? (item.secretKind ?? "") : ((try? resolveFullText(for: item.id)) ?? "")
        let ocr = item.isSecret ? "" : (overrideOCR ?? item.ocrText ?? "")
        let combined = [fullText, ocr].filter { !$0.isEmpty }.joined(separator: "\n")

        try insertFTSRow(
            rowId: item.rowId,
            searchableText: combined,
            sourceAppName: item.sourceAppName ?? "",
            sourceURL: item.sourceURL ?? "",
            sourceWindowTitle: item.sourceWindowTitle ?? "",
            favoriteTitle: overrideFavoriteTitle ?? item.favoriteTitle ?? ""
        )
    }

    /// Converts arbitrary user input into a safe FTS5 prefix MATCH expression.
    public static func buildFTSQuery(from rawQuery: String) -> String? {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Split on whitespace and strip characters that break FTS5 syntax
        let terms = trimmed
            .split(whereSeparator: \.isWhitespace)
            .map { token -> String in
                let escaped = String(token).replacingOccurrences(of: "\"", with: "")
                return escaped
            }
            .filter { !$0.isEmpty }

        guard !terms.isEmpty else { return nil }
        return terms.map { "\"\($0)\"*" }.joined(separator: " ")
    }

    // MARK: - Low-level SQLite Helpers

    private static let itemColumns = """
    rowid, id, content_hash, item_type, preview_text, content_text,
    is_compressed, ocr_text, image_rel_path, thumbnail_rel_path, image_is_archived,
    byte_size, original_byte_size,
    source_app_name, source_app_bundle_id, source_url, source_window_title,
    is_favorite, favorite_group_id, favorite_title,
    is_secret, secret_kind, expires_at, created_at, last_copied_at, copy_count
    """

    private static func readItem(from stmt: OpaquePointer?) -> ClipboardItem {
        let rowId = sqlite3_column_int64(stmt, 0)
        let id = UUID(uuidString: readOptionalText(stmt, column: 1) ?? "") ?? UUID()
        let contentHash = readOptionalText(stmt, column: 2) ?? ""
        let category = ItemCategory(rawValue: readOptionalText(stmt, column: 3) ?? "text") ?? .text
        let previewText = readOptionalText(stmt, column: 4) ?? ""
        let contentText = readOptionalText(stmt, column: 5)
        let isCompressed = sqlite3_column_int(stmt, 6) != 0
        let ocrText = readOptionalText(stmt, column: 7)
        let imageRelPath = readOptionalText(stmt, column: 8)
        let thumbnailRelPath = readOptionalText(stmt, column: 9)
        let imageIsArchived = sqlite3_column_int(stmt, 10) != 0
        let byteSize = Int(sqlite3_column_int(stmt, 11))
        let originalByteSize = Int(sqlite3_column_int(stmt, 12))
        let sourceAppName = readOptionalText(stmt, column: 13)
        let sourceAppBundleId = readOptionalText(stmt, column: 14)
        let sourceURL = readOptionalText(stmt, column: 15)
        let sourceWindowTitle = readOptionalText(stmt, column: 16)
        let isFavorite = sqlite3_column_int(stmt, 17) != 0
        let favoriteGroupId = readOptionalText(stmt, column: 18).flatMap(UUID.init(uuidString:))
        let favoriteTitle = readOptionalText(stmt, column: 19)
        let isSecret = sqlite3_column_int(stmt, 20) != 0
        let secretKind = readOptionalText(stmt, column: 21)
        let expiresAt: Date? = sqlite3_column_type(stmt, 22) == SQLITE_NULL
            ? nil
            : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 22))
        let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 23))
        let lastCopiedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 24))
        let copyCount = Int(sqlite3_column_int(stmt, 25))

        return ClipboardItem(
            rowId: rowId,
            id: id,
            contentHash: contentHash,
            category: category,
            previewText: previewText,
            contentText: contentText,
            isCompressed: isCompressed,
            ocrText: ocrText,
            imageRelPath: imageRelPath,
            thumbnailRelPath: thumbnailRelPath,
            imageIsArchived: imageIsArchived,
            byteSize: byteSize,
            originalByteSize: originalByteSize,
            sourceAppName: sourceAppName,
            sourceAppBundleId: sourceAppBundleId,
            sourceURL: sourceURL,
            sourceWindowTitle: sourceWindowTitle,
            isFavorite: isFavorite,
            favoriteGroupId: favoriteGroupId,
            favoriteTitle: favoriteTitle,
            isSecret: isSecret,
            secretKind: secretKind,
            expiresAt: expiresAt,
            createdAt: createdAt,
            lastCopiedAt: lastCopiedAt,
            copyCount: copyCount
        )
    }

    private func prepare(_ sql: String) throws -> OpaquePointer? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Unknown"
            throw DatabaseError.prepareFailed("\(msg) — SQL: \(sql)")
        }
        return stmt
    }

    private func stepDone(_ stmt: OpaquePointer?) throws {
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "Code \(rc)"
            throw DatabaseError.stepFailed(msg)
        }
    }

    private static func executeStatic(sql: String, db: OpaquePointer?) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "Unknown error"
            sqlite3_free(errMsg)
            throw DatabaseError.executionFailed(msg)
        }
    }

    private static func bindText(_ stmt: OpaquePointer?, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
    }

    private static func bindOptionalText(_ stmt: OpaquePointer?, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private static func readOptionalText(_ stmt: OpaquePointer?, column: Int32) -> String? {
        guard sqlite3_column_type(stmt, column) != SQLITE_NULL,
              let cStr = sqlite3_column_text(stmt, column) else {
            return nil
        }
        return String(cString: cStr)
    }

    private enum SQLBinding {
        case text(String)
        case double(Double)

        func bind(to stmt: OpaquePointer?, index: Int32) {
            switch self {
            case .text(let value):
                DatabaseManager.bindText(stmt, index: index, value: value)
            case .double(let value):
                sqlite3_bind_double(stmt, index, value)
            }
        }
    }
}
