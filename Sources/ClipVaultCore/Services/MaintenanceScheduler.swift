import Foundation

/// Runs periodic local-first maintenance:
/// - Every 60s: purges expired secrets (30-min TTL) from SQLite and FTS5.
/// - On startup + every 12h: LZFSE-compresses old texts (> 7d), HEIC/JPEG-archives old images (> 14d),
///   prunes non-favorite entries older than retention period (90d), removes orphan image files, and vacuums.
public actor MaintenanceScheduler {
    private let database: DatabaseManager
    private let imageStore: ImageStore
    private var secretTask: Task<Void, Never>?
    private var optimizationTask: Task<Void, Never>?

    public init(database: DatabaseManager, imageStore: ImageStore) {
        self.database = database
        self.imageStore = imageStore
    }

    public func start(
        settingsProvider: @escaping @Sendable () async -> AppSettings,
        onDataChanged: @escaping @Sendable () async -> Void
    ) {
        stop()

        secretTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled, let self else { break }
                if let removed = try? await self.purgeExpiredSecretsNow(), removed > 0 {
                    await onDataChanged()
                }
            }
        }

        optimizationTask = Task.detached(priority: .background) { [weak self] in
            // Short initial delay so app startup remains instantaneous
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                guard let self else { break }
                let settings = await settingsProvider()
                let summary = await self.runFullOptimization(settings: settings)
                if summary.expiredSecretsRemoved > 0 || summary.textsCompressed > 0 ||
                    summary.imagesArchived > 0 || summary.oldItemsPruned > 0 {
                    await onDataChanged()
                }
                try? await Task.sleep(for: .seconds(12 * 3600))
            }
        }
    }

    public func stop() {
        secretTask?.cancel()
        secretTask = nil
        optimizationTask?.cancel()
        optimizationTask = nil
    }

    @discardableResult
    public func purgeExpiredSecretsNow(now: Date = Date()) async throws -> Int {
        let removed = try await database.purgeExpiredSecrets(now: now)
        if removed > 0 {
            let referenced = try await database.allReferencedMediaPaths()
            imageStore.cleanupOrphanFiles(keeping: referenced)
        }
        return removed
    }

    @discardableResult
    public func runFullOptimization(settings: AppSettings, now: Date = Date()) async -> MaintenanceSummary {
        let expiredSecrets = (try? await database.purgeExpiredSecrets(now: now)) ?? 0
        let textsCompressed = (try? await database.compressOldTextItems(
            olderThanDays: settings.textCompressionAgeDays,
            now: now
        )) ?? 0

        var imagesArchived = 0
        if let candidates = try? await database.fetchArchivableImages(
            olderThanDays: settings.imageCompressionAgeDays,
            now: now
        ) {
            for candidate in candidates {
                if let archived = try? imageStore.archiveImage(
                    relativePath: candidate.imageRelPath,
                    contentHash: candidate.contentHash
                ) {
                    if (try? await database.markImageArchived(
                        id: candidate.id,
                        newImageRelPath: archived.newRelPath,
                        newByteSize: archived.newBytes
                    )) != nil {
                        imagesArchived += 1
                    }
                }
            }
        }

        let oldPruned = (try? await database.pruneOldItems(
            olderThanDays: settings.retentionDays,
            now: now
        )) ?? 0

        var orphansRemoved = 0
        if let referenced = try? await database.allReferencedMediaPaths() {
            orphansRemoved = imageStore.cleanupOrphanFiles(keeping: referenced)
        }

        if expiredSecrets > 0 || textsCompressed > 0 || imagesArchived > 0 || oldPruned > 0 {
            try? await database.incrementalVacuum()
        }

        return MaintenanceSummary(
            expiredSecretsRemoved: expiredSecrets,
            textsCompressed: textsCompressed,
            imagesArchived: imagesArchived,
            oldItemsPruned: oldPruned,
            orphanImagesRemoved: orphansRemoved
        )
    }
}
