import AppKit
import ClipVaultCore
import SwiftUI

@MainActor
private final class PopoverUIState: ObservableObject {
    @Published var showingNewGroupSheet = false
    @Published var newGroupName = ""
    @Published var newGroupIcon = "folder"

    @Published var showingNewFavoriteSheet = false
    @Published var newFavTitle = ""
    @Published var newFavContent = ""
    @Published var newFavGroupId: UUID? = nil

    @Published var renamingGroup: FavoriteGroup? = nil
    @Published var renameGroupText = ""

    @Published var confirmingClearHistory = false
}

struct PopoverRootView: View {
    @ObservedObject var viewModel: HistoryViewModel
    @FocusState private var isSearchFocused: Bool
    @StateObject private var uiState = PopoverUIState()

    private let availableGroupIcons = [
        "folder", "star", "briefcase", "person", "chevron.left.forwardslash.chevron.right",
        "bookmark", "bolt", "terminal", "envelope", "link", "tag", "doc.text"
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            if let inspected = viewModel.inspectedItem {
                ItemDetailView(
                    item: inspected,
                    fullText: viewModel.inspectedFullText,
                    viewModel: viewModel
                )
            } else {
                mainContent
            }

            if let toast = viewModel.toastMessage {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.accentColor.opacity(0.92)))
                    .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
                    .padding(.bottom, 42)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.16), value: viewModel.toastMessage)
        .frame(width: 460, height: 600)
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                isSearchFocused = true
            }
        }
        .sheet(isPresented: $uiState.showingNewGroupSheet) {
            newGroupSheet
        }
        .sheet(isPresented: $uiState.showingNewFavoriteSheet) {
            newFavoriteSheet
        }
        .sheet(item: $uiState.renamingGroup) { group in
            renameGroupSheet(group: group)
        }
        .alert("¿Limpiar historial?", isPresented: $uiState.confirmingClearHistory) {
            Button("Cancelar", role: .cancel) {}
            Button("Limpiar", role: .destructive) {
                viewModel.clearNonFavoriteHistory()
            }
        } message: {
            Text("Se eliminarán todos los elementos que no sean favoritos. Tus favoritos y sus grupos permanecerán intactos.")
        }
    }

    private var mainContent: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            searchBar
            if viewModel.selectedTab == .history {
                historyFiltersBar
            } else {
                favoritesGroupsBar
            }
            Divider()
            itemsList
            Divider()
            footerBar
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Picker("", selection: $viewModel.selectedTab) {
                Label("Historial", systemImage: "clock.arrow.circlepath").tag(PopoverTab.history)
                Label("Favoritos", systemImage: "star.fill").tag(PopoverTab.favorites)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: 230)

            Spacer()

            Button {
                viewModel.togglePaused()
            } label: {
                Image(systemName: viewModel.isPaused ? "play.circle.fill" : "pause.circle")
                    .foregroundStyle(viewModel.isPaused ? .orange : .secondary)
            }
            .buttonStyle(.borderless)
            .help(viewModel.isPaused ? "Reanudar captura del portapapeles" : "Pausar captura temporalmente")

            Button {
                viewModel.onRequestOpenSettings?()
            } label: {
                Image(systemName: "gearshape")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Ajustes de ClipVault")

            Menu {
                Button("Abrir Ajustes…") { viewModel.onRequestOpenSettings?() }
                Button(viewModel.isPaused ? "Reanudar captura" : "Pausar captura") {
                    viewModel.togglePaused()
                }
                Divider()
                Button("Limpiar historial (mantener favoritos)", role: .destructive) {
                    uiState.confirmingClearHistory = true
                }
                Divider()
                Button("Salir de ClipVault") {
                    NSApp.terminate(nil)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .font(.system(size: 13))

            TextField(
                viewModel.selectedTab == .history
                    ? "Buscar… (ej. app:safari tipo:codigo fecha:ayer)"
                    : "Buscar en favoritos por título o contenido…",
                text: $viewModel.searchQuery
            )
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .focused($isSearchFocused)

            if !viewModel.searchQuery.isEmpty {
                Button {
                    viewModel.searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    // MARK: - History Filters

    private var historyFiltersBar: some View {
        VStack(spacing: 6) {
            // Category pills
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterPill(
                        title: "Todos",
                        icon: nil,
                        isSelected: viewModel.selectedCategory == nil
                    ) {
                        viewModel.selectedCategory = nil
                    }
                    ForEach(ItemCategory.allCases) { category in
                        filterPill(
                            title: category.displayName,
                            icon: category.systemImage,
                            isSelected: viewModel.selectedCategory == category
                        ) {
                            viewModel.selectedCategory = (viewModel.selectedCategory == category) ? nil : category
                        }
                    }
                }
                .padding(.horizontal, 12)
            }

            // Context filters: App + Date Range
            HStack(spacing: 8) {
                Menu {
                    Button("Todas las apps") {
                        viewModel.selectedAppBundleId = nil
                    }
                    if !viewModel.availableApps.isEmpty {
                        Divider()
                        ForEach(viewModel.availableApps) { app in
                            Button(app.name) {
                                viewModel.selectedAppBundleId = app.bundleId
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "app.dashed")
                            .font(.caption2)
                        Text(selectedAppLabel)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(viewModel.selectedAppBundleId != nil ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Menu {
                    ForEach(DateRangeFilter.allCases) { range in
                        Button(range.displayName) {
                            viewModel.selectedDateRange = range
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.caption2)
                        Text(viewModel.selectedDateRange.displayName)
                            .font(.caption)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(viewModel.selectedDateRange != .all ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06))
                    )
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Spacer()

                if viewModel.hasActiveFilters {
                    Button("Limpiar filtros") {
                        viewModel.resetFilters()
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }

    private var selectedAppLabel: String {
        guard let id = viewModel.selectedAppBundleId else { return "Todas las apps" }
        return viewModel.availableApps.first(where: { $0.bundleId == id })?.name ?? id
    }

    // MARK: - Favorites Groups Bar

    private var favoritesGroupsBar: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    filterPill(
                        title: "Todos",
                        icon: "star.fill",
                        isSelected: viewModel.selectedFavoriteGroupId == nil
                    ) {
                        viewModel.selectedFavoriteGroupId = nil
                    }

                    ForEach(viewModel.favoriteGroups) { group in
                        filterPill(
                            title: group.name,
                            icon: group.icon,
                            isSelected: viewModel.selectedFavoriteGroupId == group.id
                        ) {
                            viewModel.selectedFavoriteGroupId = (viewModel.selectedFavoriteGroupId == group.id) ? nil : group.id
                        }
                        .contextMenu {
                            Button("Renombrar grupo…") {
                                uiState.renamingGroup = group
                                uiState.renameGroupText = group.name
                            }
                            Divider()
                            Button("Eliminar grupo", role: .destructive) {
                                viewModel.deleteFavoriteGroup(id: group.id)
                            }
                        }
                    }

                    Button {
                        uiState.newGroupName = ""
                        uiState.newGroupIcon = "folder"
                        uiState.showingNewGroupSheet = true
                    } label: {
                        Label("Grupo", systemImage: "folder.badge.plus")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.18), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
            }

            HStack {
                Text("Haz clic en cualquier favorito para copiarlo al instante")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    uiState.newFavTitle = ""
                    uiState.newFavContent = ""
                    uiState.newFavGroupId = viewModel.selectedFavoriteGroupId ?? viewModel.favoriteGroups.first?.id
                    uiState.showingNewFavoriteSheet = true
                } label: {
                    Label("Nuevo favorito", systemImage: "plus.circle.fill")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
    }

    private func filterPill(title: String, icon: String?, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption2)
                }
                Text(title)
                    .font(.caption)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(isSelected ? .white : .primary)
            .background(
                Capsule()
                    .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.07))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Items List

    private var itemsList: some View {
        Group {
            if viewModel.items.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: viewModel.selectedTab == .favorites ? "star.slash" : "doc.on.clipboard")
                        .font(.system(size: 32))
                        .foregroundStyle(.tertiary)
                    Text(emptyTitle)
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text(emptySubtitle)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(viewModel.items) { item in
                            ClipboardItemRowView(
                                item: item,
                                groupName: viewModel.groupName(for: item.favoriteGroupId),
                                viewModel: viewModel
                            )
                        }

                        if viewModel.hasMore {
                            Button("Cargar más…") {
                                viewModel.loadMore()
                            }
                            .font(.caption)
                            .buttonStyle(.bordered)
                            .padding(.vertical, 8)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    private var emptyTitle: String {
        if viewModel.selectedTab == .favorites {
            return "Sin favoritos en esta vista"
        }
        return viewModel.hasActiveFilters ? "Sin resultados" : "Historial vacío"
    }

    private var emptySubtitle: String {
        if viewModel.selectedTab == .favorites {
            return "Marca cualquier elemento con ★ o crea uno nuevo con «+ Nuevo favorito» para copiarlo en 1 clic."
        }
        if viewModel.hasActiveFilters {
            return "Prueba cambiando la búsqueda o limpiando los filtros de tipo, app o fecha."
        }
        return "Copia texto, código, enlaces o imágenes en cualquier app para verlos aquí automáticamente."
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            if viewModel.isPaused {
                Label("Pausado", systemImage: "pause.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
            } else {
                Circle()
                    .fill(.green)
                    .frame(width: 6, height: 6)
            }

            Text("\(viewModel.storageStats.totalItems) ítems · \(formatBytes(viewModel.storageStats.totalDiskBytes))")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if viewModel.storageStats.compressedItems > 0 {
                Text("(\(viewModel.storageStats.compressedItems) comp.)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            Spacer()

            if viewModel.settings.enableGlobalShortcut {
                Text("⌘⇧V")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06)))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
    }

    // MARK: - Sheets

    private var newGroupSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Nuevo grupo de favoritos")
                .font(.headline)

            TextField("Nombre del grupo (ej. Trabajo, Prompts, Clientes)", text: $uiState.newGroupName)
                .textFieldStyle(.roundedBorder)

            Text("Icono")
                .font(.caption)
                .foregroundStyle(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32)), count: 6), spacing: 8) {
                ForEach(availableGroupIcons, id: \.self) { icon in
                    Button {
                        uiState.newGroupIcon = icon
                    } label: {
                        Image(systemName: icon)
                            .frame(width: 28, height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(uiState.newGroupIcon == icon ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(uiState.newGroupIcon == icon ? Color.accentColor : Color.clear, lineWidth: 1.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Spacer()
                Button("Cancelar") { uiState.showingNewGroupSheet = false }
                Button("Crear") {
                    viewModel.createFavoriteGroup(name: uiState.newGroupName, icon: uiState.newGroupIcon)
                    uiState.showingNewGroupSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(uiState.newGroupName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 300)
    }

    private func renameGroupSheet(group: FavoriteGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Renombrar grupo")
                .font(.headline)
            TextField("Nuevo nombre", text: $uiState.renameGroupText)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancelar") { uiState.renamingGroup = nil }
                Button("Guardar") {
                    viewModel.renameFavoriteGroup(id: group.id, name: uiState.renameGroupText)
                    uiState.renamingGroup = nil
                }
                .buttonStyle(.borderedProminent)
                .disabled(uiState.renameGroupText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 280)
    }

    private var newFavoriteSheet: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Nuevo favorito rápido")
                .font(.headline)

            TextField("Título o alias opcional (ej. Firma, Query SQL)", text: $uiState.newFavTitle)
                .textFieldStyle(.roundedBorder)

            Picker("Grupo", selection: $uiState.newFavGroupId) {
                Text("Sin grupo").tag(UUID?.none)
                ForEach(viewModel.favoriteGroups) { group in
                    Label(group.name, systemImage: group.icon).tag(UUID?.some(group.id))
                }
            }

            Text("Contenido a copiar")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $uiState.newFavContent)
                .font(.system(size: 12, design: .monospaced))
                .frame(height: 110)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.15)))

            HStack {
                Spacer()
                Button("Cancelar") { uiState.showingNewFavoriteSheet = false }
                Button("Guardar favorito") {
                    viewModel.createManualFavorite(
                        title: uiState.newFavTitle.isEmpty ? nil : uiState.newFavTitle,
                        content: uiState.newFavContent,
                        groupId: uiState.newFavGroupId
                    )
                    uiState.showingNewFavoriteSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(uiState.newFavContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 360)
    }

    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
