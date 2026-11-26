import ClipVaultCore
import Foundation
import Testing

@Suite("DatabaseManager & FTS5 Tests")
struct DatabaseManagerTests {
    @Test("Context-aware deduplication preserves distinct app/URL entries")
    func contextAwareDeduplication() async throws {
        let db = try DatabaseManager(inMemory: true)
        let hash = ImageStore.sha256Hex(of: "SELECT * FROM users;")

        let first = try await db.saveItem(NewClipboardRecord(
            contentHash: hash,
            category: .code,
            previewText: "SELECT * FROM users;",
            contentText: "SELECT * FROM users;",
            byteSize: 20,
            originalByteSize: 20,
            sourceAppName: "Safari",
            sourceAppBundleId: "com.apple.Safari",
            sourceURL: "https://docs.example.com/sql"
        ))

        // Same content + same app + same URL => deduplicates and increments copyCount
        let duplicate = try await db.saveItem(NewClipboardRecord(
            contentHash: hash,
            category: .code,
            previewText: "SELECT * FROM users;",
            contentText: "SELECT * FROM users;",
            byteSize: 20,
            originalByteSize: 20,
            sourceAppName: "Safari",
            sourceAppBundleId: "com.apple.Safari",
            sourceURL: "https://docs.example.com/sql"
        ))
        #expect(duplicate.id == first.id)
        #expect(duplicate.copyCount == 2)

        // Same content from VS Code => creates distinct record preserving context!
        let fromVSCode = try await db.saveItem(NewClipboardRecord(
            contentHash: hash,
            category: .code,
            previewText: "SELECT * FROM users;",
            contentText: "SELECT * FROM users;",
            byteSize: 20,
            originalByteSize: 20,
            sourceAppName: "Visual Studio Code",
            sourceAppBundleId: "com.microsoft.VSCode",
            sourceURL: nil
        ))
        #expect(fromVSCode.id != first.id)

        let all = try await db.fetchItems()
        #expect(all.count == 2)
    }

    @Test("FTS5 search is diacritic-insensitive and combines with app/date/type filters")
    func fts5AndContextFiltering() async throws {
        let db = try DatabaseManager(inMemory: true)
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!

        _ = try await db.saveItem(NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: "Artículo sobre programación en Swift"),
            category: .text,
            previewText: "Artículo sobre programación en Swift",
            contentText: "Artículo sobre programación en Swift",
            sourceAppName: "Safari",
            sourceAppBundleId: "com.apple.Safari",
            sourceURL: "https://developer.apple.com/swift",
            createdAt: yesterday
        ))

        _ = try await db.saveItem(NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: "func calcularTotal() -> Int { return 42 }"),
            category: .code,
            previewText: "func calcularTotal() -> Int { return 42 }",
            contentText: "func calcularTotal() -> Int { return 42 }",
            sourceAppName: "Visual Studio Code",
            sourceAppBundleId: "com.microsoft.VSCode",
            createdAt: now
        ))

        // Diacritic-insensitive search ("programacion" matches "programación")
        let diacriticResults = try await db.fetchItems(filter: SearchFilter(query: "programacion"), now: now)
        #expect(diacriticResults.count == 1)
        #expect(diacriticResults.first?.sourceAppName == "Safari")

        // Inline token filter: "todo lo que copié ayer desde Safari"
        let safariYesterday = try await db.fetchItems(
            filter: SearchFilter(query: "app:safari fecha:ayer"),
            now: now
        )
        #expect(safariYesterday.count == 1)
        #expect(safariYesterday.first?.sourceURL == "https://developer.apple.com/swift")

        // Structured filter: "solo código copiado desde VS Code"
        let vscodeCode = try await db.fetchItems(
            filter: SearchFilter(category: .code, sourceAppBundleId: "com.microsoft.VSCode"),
            now: now
        )
        #expect(vscodeCode.count == 1)
        #expect(vscodeCode.first?.contentText?.contains("calcularTotal") == true)
    }

    @Test("Favorite groups CRUD, assignment, manual favorite creation and filtering")
    func favoriteGroupsWorkflow() async throws {
        let db = try DatabaseManager(inMemory: true)

        // Default seeded groups exist
        let initialGroups = try await db.fetchFavoriteGroups()
        #expect(initialGroups.count == 4)

        // Create custom group
        let workGroup = try await db.createFavoriteGroup(name: "Prompts IA", icon: "bolt")
        #expect(workGroup.name == "Prompts IA")

        // Create manual favorite inside custom group
        let fav = try await db.createManualFavorite(
            title: "Revisor de PR",
            content: "Revisa este diff buscando bugs de concurrencia.",
            category: .text,
            groupId: workGroup.id
        )
        #expect(fav.isFavorite == true)
        #expect(fav.favoriteGroupId == workGroup.id)
        #expect(fav.favoriteTitle == "Revisor de PR")

        // Filter favorites by group and search by favorite alias
        let filtered = try await db.fetchItems(filter: SearchFilter(
            query: "Revisor",
            onlyFavorites: true,
            favoriteGroupId: workGroup.id
        ))
        #expect(filtered.count == 1)
        #expect(filtered.first?.id == fav.id)

        // Deleting group preserves the favorite item (sets favoriteGroupId to nil)
        try await db.deleteFavoriteGroup(id: workGroup.id)
        let afterGroupDelete = try await db.fetchItem(byId: fav.id)
        #expect(afterGroupDelete?.isFavorite == true)
        #expect(afterGroupDelete?.favoriteGroupId == nil)
    }

    @Test("Secrets are never indexed in FTS5 and are purged upon expiration")
    func secretsNeverIndexedAndAutoExpire() async throws {
        let db = try DatabaseManager(inMemory: true)
        let now = Date()
        let expiresSoon = now.addingTimeInterval(30 * 60)
        let secretValue = ["AKIA", "IOSFODNN7EXAMPLE"].joined()

        let saved = try await db.saveItem(NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: secretValue),
            category: .text,
            previewText: "•••••••• (AWS Access Key)",
            contentText: secretValue,
            sourceAppName: "Terminal",
            sourceAppBundleId: "com.apple.Terminal",
            isSecret: true,
            secretKind: "AWS Access Key",
            expiresAt: expiresSoon,
            createdAt: now
        ))

        // Searching for the raw secret token MUST return 0 results (never entered FTS5)
        let rawSearch = try await db.fetchItems(filter: SearchFilter(query: secretValue), now: now)
        #expect(rawSearch.isEmpty)

        // Visible before expiration
        let beforeExpiry = try await db.fetchItems(now: now.addingTimeInterval(60))
        #expect(beforeExpiry.count == 1)
        #expect(beforeExpiry.first?.id == saved.id)

        // Purged after 31 minutes
        let purgedCount = try await db.purgeExpiredSecrets(now: now.addingTimeInterval(31 * 60))
        #expect(purgedCount == 1)

        let afterExpiry = try await db.fetchItems(now: now.addingTimeInterval(31 * 60))
        #expect(afterExpiry.isEmpty)
    }
}
