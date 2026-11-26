import AppKit
import ClipVaultCore
import Combine
import Foundation

enum PopoverTab: String, CaseIterable, Identifiable {
    case history = "Historial"
    case favorites = "Favoritos"

    var id: String { rawValue }
}

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published var selectedTab: PopoverTab = .history {
        didSet {
            if selectedTab == .history {
                selectedFavoriteGroupId = nil
            }
            reloadImmediate()
        }
    }

    @Published var searchQuery: String = "" {
        didSet { scheduleDebouncedReload() }
    }

    @Published var selectedCategory: ItemCategory? = nil {
        didSet { reloadImmediate() }
    }

    @Published var selectedAppBundleId: String? = nil {
        didSet { reloadImmediate() }
    }

    @Published var selectedDateRange: DateRangeFilter = .all {
        didSet { reloadImmediate() }
    }

    @Published var selectedFavoriteGroupId: UUID? = nil {
        didSet { reloadImmediate() }
    }

    @Published var items: [ClipboardItem] = []
    @Published var favoriteGroups: [FavoriteGroup] = []
    @Published var availableApps: [SourceAppInfo] = []
    @Published var storageStats: StorageStats = StorageStats()
    @Published var hasMore: Bool = false
    @Published var isPaused: Bool = false
    @Published var toastMessage: String? = nil

    @Published var inspectedItem: ClipboardItem? = nil
    @Published var inspectedFullText: String? = nil

    @Published var settings: AppSettings

    let coordinator: ClipboardCoordinator
    var onRequestClosePopover: (() -> Void)?
    var onRequestOpenSettings: (() -> Void)?

    private let pageSize = 50
    private var currentOffset = 0
    private var searchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init(coordinator: ClipboardCoordinator) {
        self.coordinator = coordinator
        self.settings = coordinator.settings
        self.isPaused = coordinator.isPaused

        coordinator.onHistoryChanged = { [weak self] in
            self?.reloadImmediate()
        }
    }

    func refreshAll() {
        isPaused = coordinator.isPaused
        settings = coordinator.settings
        reloadImmediate()
    }

    func reloadImmediate() {
        searchTask?.cancel()
        currentOffset = 0
        Task {
            await loadPage(reset: true)
            await loadMetadata()
        }
    }

    func loadMore() {
        guard hasMore else { return }
        Task {
            await loadPage(reset: false)
        }
    }

    func resetFilters() {
        searchQuery = ""
        selectedCategory = nil
        selectedAppBundleId = nil
        selectedDateRange = .all
        selectedFavoriteGroupId = nil
        reloadImmediate()
    }

    var hasActiveFilters: Bool {
        !searchQuery.isEmpty || selectedCategory != nil || selectedAppBundleId != nil || selectedDateRange != .all || selectedFavoriteGroupId != nil
    }

    // MARK: - Copy Actions (Single click -> Copy to pasteboard)

    func copyItem(_ item: ClipboardItem) {
        Task {
            await coordinator.copyItemToPasteboard(item)
            showToast(item.category == .image ? "Imagen copiada ✓" : "Copiado ✓")
            if settings.closePopoverOnCopy {
                try? await Task.sleep(for: .milliseconds(160))
                onRequestClosePopover?()
            }
        }
    }

    func copyOCRText(_ item: ClipboardItem) {
        coordinator.copyOCRTextToPasteboard(item)
        showToast("Texto OCR copiado ✓")
        if settings.closePopoverOnCopy {
            Task {
                try? await Task.sleep(for: .milliseconds(160))
                onRequestClosePopover?()
            }
        }
    }

    func openItemURL(_ item: ClipboardItem) {
        guard let urlStr = item.sourceURL, let url = URL(string: urlStr) else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Detail Inspection

    func inspectItem(_ item: ClipboardItem) {
        inspectedItem = item
        inspectedFullText = item.contentText
        Task {
            if let resolved = try? await coordinator.database.resolveFullText(for: item.id) {
                if inspectedItem?.id == item.id {
                    inspectedFullText = resolved
                }
            }
        }
    }

    func closeInspection() {
        inspectedItem = nil
        inspectedFullText = nil
    }

    // MARK: - Favorites & Groups

    func toggleFavorite(_ item: ClipboardItem, groupId: UUID? = nil) {
        let targetFavorite = !item.isFavorite
        let chosenGroupId = targetFavorite ? (groupId ?? selectedFavoriteGroupId ?? favoriteGroups.first?.id) : nil
        Task {
            try? await coordinator.database.setFavorite(
                itemId: item.id,
                isFavorite: targetFavorite,
                groupId: chosenGroupId,
                title: item.favoriteTitle
            )
            await loadPage(reset: true)
            await loadMetadata()
            if inspectedItem?.id == item.id,
               let refreshed = try? await coordinator.database.fetchItem(byId: item.id) {
                inspectedItem = refreshed
            }
            showToast(targetFavorite ? "Agregado a Favoritos ★" : "Quitado de Favoritos")
        }
    }

    func updateFavoriteDetails(itemId: UUID, isFavorite: Bool, groupId: UUID?, title: String?) {
        Task {
            try? await coordinator.database.setFavorite(
                itemId: itemId,
                isFavorite: isFavorite,
                groupId: groupId,
                title: title
            )
            await loadPage(reset: true)
            await loadMetadata()
            if inspectedItem?.id == itemId,
               let refreshed = try? await coordinator.database.fetchItem(byId: itemId) {
                inspectedItem = refreshed
            }
            showToast("Favorito actualizado ✓")
        }
    }

    func createFavoriteGroup(name: String, icon: String = "folder") {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task {
            if let created = try? await coordinator.database.createFavoriteGroup(name: trimmed, icon: icon) {
                await loadMetadata()
                selectedFavoriteGroupId = created.id
                showToast("Grupo «\(created.name)» creado")
            }
        }
    }

    func renameFavoriteGroup(id: UUID, name: String, icon: String? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task {
            try? await coordinator.database.renameFavoriteGroup(id: id, name: trimmed, icon: icon)
            await loadMetadata()
        }
    }

    func deleteFavoriteGroup(id: UUID) {
        Task {
            try? await coordinator.database.deleteFavoriteGroup(id: id)
            if selectedFavoriteGroupId == id {
                selectedFavoriteGroupId = nil
            }
            await loadMetadata()
            await loadPage(reset: true)
            showToast("Grupo eliminado")
        }
    }

    func createManualFavorite(title: String?, content: String, groupId: UUID?) {
        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContent.isEmpty else { return }
        let category = ContentClassifier.classify(text: trimmedContent)
        let targetGroup = groupId ?? selectedFavoriteGroupId ?? favoriteGroups.first?.id
        Task {
            if (try? await coordinator.database.createManualFavorite(
                title: title,
                content: trimmedContent,
                category: category,
                groupId: targetGroup
            )) != nil {
                await loadPage(reset: true)
                await loadMetadata()
                showToast("Favorito guardado ★")
            }
        }
    }

    // MARK: - Deletion, Pause & Maintenance

    func deleteItem(_ item: ClipboardItem) {
        Task {
            try? await coordinator.database.deleteItem(id: item.id)
            if let referenced = try? await coordinator.database.allReferencedMediaPaths() {
                coordinator.imageStore.cleanupOrphanFiles(keeping: referenced)
            }
            if inspectedItem?.id == item.id {
                closeInspection()
            }
            await loadPage(reset: true)
            await loadMetadata()
        }
    }

    func clearNonFavoriteHistory() {
        Task {
            let deleted = (try? await coordinator.database.clearNonFavoriteHistory()) ?? 0
            if let referenced = try? await coordinator.database.allReferencedMediaPaths() {
                coordinator.imageStore.cleanupOrphanFiles(keeping: referenced)
            }
            try? await coordinator.database.incrementalVacuum()
            await loadPage(reset: true)
            await loadMetadata()
            showToast("Se limpiaron \(deleted) elementos (Favoritos intactos)")
        }
    }

    func togglePaused() {
        coordinator.togglePaused()
        isPaused = coordinator.isPaused
        showToast(isPaused ? "Captura pausada" : "Captura reanudada")
    }

    func updateSettings(_ newSettings: AppSettings) {
        self.settings = newSettings
        coordinator.updateSettings(newSettings)
    }

    func runOptimizationNow() async -> MaintenanceSummary {
        let summary = await coordinator.runOptimizationNow()
        await loadPage(reset: true)
        await loadMetadata()
        return summary
    }

    func groupName(for id: UUID?) -> String? {
        guard let id else { return nil }
        return favoriteGroups.first(where: { $0.id == id })?.name
    }

    func imageURL(for relativePath: String?) -> URL? {
        guard let relativePath else { return nil }
        return coordinator.imageStore.url(forRelativePath: relativePath)
    }

    // MARK: - Internal Helpers

    private func scheduleDebouncedReload() {
        searchTask?.cancel()
        searchTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled, let self else { return }
            self.currentOffset = 0
            await self.loadPage(reset: true)
        }
    }

    private func loadPage(reset: Bool) async {
        let offset = reset ? 0 : currentOffset
        let filter = SearchFilter(
            query: searchQuery,
            category: selectedTab == .history ? selectedCategory : nil,
            sourceAppBundleId: selectedTab == .history ? selectedAppBundleId : nil,
            dateRange: selectedTab == .history ? selectedDateRange : .all,
            onlyFavorites: selectedTab == .favorites,
            favoriteGroupId: selectedTab == .favorites ? selectedFavoriteGroupId : nil,
            limit: pageSize + 1,
            offset: offset
        )

        guard let fetched = try? await coordinator.database.fetchItems(filter: filter) else {
            return
        }

        let hasNext = fetched.count > pageSize
        let page = hasNext ? Array(fetched.prefix(pageSize)) : fetched

        if reset {
            items = page
            currentOffset = page.count
        } else {
            items.append(contentsOf: page)
            currentOffset += page.count
        }
        hasMore = hasNext
    }

    private func loadMetadata() async {
        if let groups = try? await coordinator.database.fetchFavoriteGroups() {
            favoriteGroups = groups
        }
        if let apps = try? await coordinator.database.listDistinctSourceApps() {
            availableApps = apps
        }
        if let stats = try? await coordinator.storageStats() {
            storageStats = stats
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
