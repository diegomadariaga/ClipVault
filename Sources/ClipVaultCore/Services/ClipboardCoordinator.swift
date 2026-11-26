import AppKit
import Foundation

@MainActor
public final class ClipboardCoordinator {
    public let database: DatabaseManager
    public let imageStore: ImageStore
    public let contextProvider: SourceContextProvider
    public let maintenance: MaintenanceScheduler
    public private(set) var monitor: ClipboardMonitor!

    public private(set) var settings: AppSettings
    public let settingsURL: URL
    public var onHistoryChanged: (() -> Void)?
    public var onSettingsChanged: ((AppSettings) -> Void)?

    public var isPaused: Bool {
        monitor?.isPaused ?? false
    }

    public init(
        baseDirectoryURL: URL = AppSettings.defaultDirectoryURL
    ) throws {
        try FileManager.default.createDirectory(at: baseDirectoryURL, withIntermediateDirectories: true)
        self.settingsURL = baseDirectoryURL.appendingPathComponent("settings.json")
        self.settings = AppSettings.load(from: settingsURL)

        let dbURL = baseDirectoryURL.appendingPathComponent("clipboard.sqlite3")
        self.database = try DatabaseManager(databaseURL: dbURL)
        self.imageStore = try ImageStore(baseDirectoryURL: baseDirectoryURL)
        self.contextProvider = SourceContextProvider()
        self.maintenance = MaintenanceScheduler(database: database, imageStore: imageStore)

        self.monitor = ClipboardMonitor { [weak self] snapshot in
            guard let self else { return }
            Task { @MainActor in
                await self.processSnapshot(snapshot)
            }
        }
    }

    public func start() {
        monitor.start()
        Task { [weak self] in
            guard let self else { return }
            let coordinator = self
            await coordinator.maintenance.start(
                settingsProvider: { [weak coordinator] in
                    await MainActor.run { coordinator?.settings ?? AppSettings() }
                },
                onDataChanged: { [weak coordinator] in
                    await MainActor.run { coordinator?.onHistoryChanged?() }
                }
            )
        }
    }

    public func stop() {
        monitor.stop()
        Task {
            await maintenance.stop()
        }
    }

    public func togglePaused() {
        monitor.setPaused(!monitor.isPaused)
    }

    public func setPaused(_ paused: Bool) {
        monitor.setPaused(paused)
    }

    public func updateSettings(_ newSettings: AppSettings) {
        self.settings = newSettings
        try? newSettings.save(to: settingsURL)
        onSettingsChanged?(newSettings)
    }

    public func runOptimizationNow() async -> MaintenanceSummary {
        let summary = await maintenance.runFullOptimization(settings: settings)
        onHistoryChanged?()
        return summary
    }

    public func storageStats() async throws -> StorageStats {
        let imgBytes = imageStore.totalDiskBytes()
        return try await database.storageStats(imagesDiskBytes: imgBytes)
    }

    // MARK: - Capture Pipeline

    private func processSnapshot(_ snapshot: PasteboardSnapshot) async {
        let currentSettings = settings

        // 1. Respect macOS standard concealed / transient password manager pasteboard markers
        if currentSettings.respectConcealedPasteboard &&
            SecretDetector.hasConcealedPasteboardType(snapshot.typeIdentifiers) {
            return
        }

        // 2. Capture active app & browser URL/incognito context
        let context = await contextProvider.captureFrontmostContext()

        // 3. Evaluate app / incognito / window-URL blacklist
        if BlacklistMatcher.match(context: context, settings: currentSettings) != nil {
            return
        }

        // 4. Process payload
        switch snapshot.payload {
        case .text(let rawText):
            await handleTextCapture(rawText, context: context, capturedAt: snapshot.capturedAt, settings: currentSettings)
        case .image(let imageData):
            await handleImageCapture(imageData, context: context, capturedAt: snapshot.capturedAt, settings: currentSettings)
        case .files(let urls):
            await handleFilesCapture(urls, context: context, capturedAt: snapshot.capturedAt)
        }
    }

    private func handleTextCapture(
        _ rawText: String,
        context: SourceContext,
        capturedAt: Date,
        settings: AppSettings
    ) async {
        let utf8ByteCount = rawText.utf8.count
        guard utf8ByteCount > 0, utf8ByteCount <= settings.maxTextBytes else { return }

        // Detect secrets by regex + Luhn validation
        var isSecret = false
        var secretKind: String?
        var expiresAt: Date?

        if let secretMatch = SecretDetector.detect(in: rawText) {
            switch settings.secretPolicy {
            case .ignore:
                return
            case .autoDelete:
                isSecret = true
                secretKind = secretMatch.kind
                expiresAt = capturedAt.addingTimeInterval(TimeInterval(max(settings.secretTTLMinutes, 1) * 60))
            }
        }

        let category = ContentClassifier.classify(text: rawText, sourceBundleId: context.bundleId)
        let hash = ImageStore.sha256Hex(of: rawText)
        let preview: String
        if isSecret {
            preview = "•••••••• (\(secretKind ?? "Secreto"))"
        } else {
            preview = makePreview(from: rawText)
        }

        let record = NewClipboardRecord(
            contentHash: hash,
            category: category,
            previewText: preview,
            contentText: rawText,
            byteSize: utf8ByteCount,
            originalByteSize: utf8ByteCount,
            sourceAppName: context.appName,
            sourceAppBundleId: context.bundleId,
            sourceURL: context.url,
            sourceWindowTitle: context.windowTitle,
            isSecret: isSecret,
            secretKind: secretKind,
            expiresAt: expiresAt,
            createdAt: capturedAt
        )

        if (try? await database.saveItem(record)) != nil {
            onHistoryChanged?()
        }
    }

    private func handleImageCapture(
        _ imageData: Data,
        context: SourceContext,
        capturedAt: Date,
        settings: AppSettings
    ) async {
        guard !imageData.isEmpty, imageData.count <= settings.maxImageBytes else { return }

        guard let stored = try? imageStore.saveImage(rawData: imageData) else { return }

        let record = NewClipboardRecord(
            contentHash: stored.contentHash,
            category: .image,
            previewText: "Imagen",
            imageRelPath: stored.imageRelPath,
            thumbnailRelPath: stored.thumbnailRelPath,
            byteSize: stored.storedBytes,
            originalByteSize: stored.originalBytes,
            sourceAppName: context.appName,
            sourceAppBundleId: context.bundleId,
            sourceURL: context.url,
            sourceWindowTitle: context.windowTitle,
            createdAt: capturedAt
        )

        guard let savedItem = try? await database.saveItem(record) else { return }
        onHistoryChanged?()

        // Automatic background OCR via Apple Vision -> index immediately in FTS5
        if !savedItem.hasOCRText {
            let itemId = savedItem.id
            let imageURL = imageStore.url(forRelativePath: stored.imageRelPath)
            let db = database
            Task.detached(priority: .utility) { [weak self] in
                if let recognized = await OCRService.recognizeText(at: imageURL) {
                    try? await db.updateOCRText(for: itemId, ocrText: recognized)
                    await MainActor.run {
                        self?.onHistoryChanged?()
                    }
                }
            }
        }
    }

    private func handleFilesCapture(
        _ urls: [URL],
        context: SourceContext,
        capturedAt: Date
    ) async {
        let paths = urls.map(\.path)
        let joinedPaths = paths.joined(separator: "\n")
        let names = urls.map(\.lastPathComponent).joined(separator: ", ")
        let preview = urls.count == 1 ? names : "\(urls.count) archivos: \(names)"
        let byteCount = joinedPaths.utf8.count

        let record = NewClipboardRecord(
            contentHash: ImageStore.sha256Hex(of: joinedPaths),
            category: .file,
            previewText: String(preview.prefix(240)),
            contentText: joinedPaths,
            byteSize: byteCount,
            originalByteSize: byteCount,
            sourceAppName: context.appName,
            sourceAppBundleId: context.bundleId,
            sourceURL: context.url,
            sourceWindowTitle: context.windowTitle,
            createdAt: capturedAt
        )

        if (try? await database.saveItem(record)) != nil {
            onHistoryChanged?()
        }
    }

    // MARK: - Copy Back to Pasteboard (Zero Accessibility required!)

    public func copyItemToPasteboard(_ item: ClipboardItem) async {
        let pb = NSPasteboard.general
        pb.clearContents()

        switch item.category {
        case .image:
            if let relPath = item.imageRelPath,
               let data = imageStore.loadData(forRelativePath: relPath),
               let nsImage = NSImage(data: data) {
                pb.writeObjects([nsImage])
                pb.setData(Data(), forType: ClipboardMonitor.internalCopyPasteboardType)
                monitor.markInternalPasteboardWrite()
            }
        case .file:
            if let fullText = try? await database.resolveFullText(for: item.id) {
                let paths = fullText.split(separator: "\n").map(String.init)
                let existingURLs = paths.compactMap { path -> NSURL? in
                    FileManager.default.fileExists(atPath: path) ? NSURL(fileURLWithPath: path) : nil
                }
                if !existingURLs.isEmpty {
                    pb.writeObjects(existingURLs)
                } else {
                    pb.setString(fullText, forType: .string)
                }
                pb.setData(Data(), forType: ClipboardMonitor.internalCopyPasteboardType)
                monitor.markInternalPasteboardWrite()
            }
        default:
            let textToCopy = (try? await database.resolveFullText(for: item.id)) ?? item.previewText
            pb.setString(textToCopy, forType: .string)
            pb.setData(Data(), forType: ClipboardMonitor.internalCopyPasteboardType)
            monitor.markInternalPasteboardWrite()
        }
    }

    public func copyOCRTextToPasteboard(_ item: ClipboardItem) {
        guard let ocrText = item.ocrText, !ocrText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(ocrText, forType: .string)
        pb.setData(Data(), forType: ClipboardMonitor.internalCopyPasteboardType)
        monitor.markInternalPasteboardWrite()
    }

    public func copyPlainTextToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        pb.setData(Data(), forType: ClipboardMonitor.internalCopyPasteboardType)
        monitor.markInternalPasteboardWrite()
    }

    private func makePreview(from text: String) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(collapsed.prefix(240))
    }
}
