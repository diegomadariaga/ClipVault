import AppKit
import ClipVaultCore
import SwiftUI

@MainActor
private final class ItemDetailUIState: ObservableObject {
    @Published var editedTitle: String
    @Published var selectedGroupId: UUID?
    @Published var revealSecret = false

    init(editedTitle: String, selectedGroupId: UUID?) {
        self.editedTitle = editedTitle
        self.selectedGroupId = selectedGroupId
    }
}

struct ItemDetailView: View {
    let item: ClipboardItem
    let fullText: String?
    @ObservedObject var viewModel: HistoryViewModel

    @StateObject private var uiState: ItemDetailUIState

    init(item: ClipboardItem, fullText: String?, viewModel: HistoryViewModel) {
        self.item = item
        self.fullText = fullText
        self.viewModel = viewModel
        _uiState = StateObject(wrappedValue: ItemDetailUIState(
            editedTitle: item.favoriteTitle ?? "",
            selectedGroupId: item.favoriteGroupId ?? viewModel.favoriteGroups.first?.id
        ))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar
            HStack {
                Button {
                    viewModel.closeInspection()
                } label: {
                    Label("Volver", systemImage: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.borderless)

                Spacer()

                Label(item.category.displayName, systemImage: item.category.systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button {
                    viewModel.copyItem(item)
                } label: {
                    Label("Copiar", systemImage: "doc.on.doc")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Main content display
                    if item.category == .image {
                        imageDetailSection
                    } else {
                        textDetailSection
                    }

                    // Favorite & Group controls
                    GroupBox("Favorito y Grupo") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Toggle("Guardar en Favoritos", isOn: Binding(
                                    get: { item.isFavorite },
                                    set: { newValue in
                                        viewModel.updateFavoriteDetails(
                                            itemId: item.id,
                                            isFavorite: newValue,
                                            groupId: uiState.selectedGroupId,
                                            title: uiState.editedTitle
                                        )
                                    }
                                ))
                                .font(.caption)
                                Spacer()
                            }

                            if item.isFavorite {
                                Picker("Grupo", selection: $uiState.selectedGroupId) {
                                    Text("Sin grupo").tag(UUID?.none)
                                    ForEach(viewModel.favoriteGroups) { group in
                                        Label(group.name, systemImage: group.icon).tag(UUID?.some(group.id))
                                    }
                                }
                                .font(.caption)

                                HStack {
                                    TextField("Alias corto opcional (ej. Firma correo)", text: $uiState.editedTitle)
                                        .textFieldStyle(.roundedBorder)
                                        .font(.caption)
                                    Button("Guardar") {
                                        viewModel.updateFavoriteDetails(
                                            itemId: item.id,
                                            isFavorite: true,
                                            groupId: uiState.selectedGroupId,
                                            title: uiState.editedTitle
                                        )
                                    }
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(4)
                    }

                    // Context & Storage Metadata
                    GroupBox("Contexto y Almacenamiento") {
                        VStack(alignment: .leading, spacing: 6) {
                            if let app = item.sourceAppName {
                                metaRow("Aplicación", value: app)
                            }
                            if let url = item.sourceURL {
                                HStack(alignment: .top) {
                                    Text("URL")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 90, alignment: .leading)
                                    Button(url) {
                                        viewModel.openItemURL(item)
                                    }
                                    .buttonStyle(.link)
                                    .font(.caption)
                                    .multilineTextAlignment(.leading)
                                }
                            }
                            if let windowTitle = item.sourceWindowTitle {
                                metaRow("Ventana", value: windowTitle)
                            }
                            metaRow("Copiado", value: item.lastCopiedAt.formatted(date: .abbreviated, time: .shortened))
                            metaRow("Veces copiado", value: "\(item.copyCount)")
                            metaRow(
                                "Almacenamiento",
                                value: storageDescription
                            )
                        }
                        .padding(4)
                    }
                }
                .padding(12)
            }
        }
    }

    @ViewBuilder
    private var textDetailSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            if item.isSecret {
                HStack {
                    Label("Secreto detectado: \(item.secretKind ?? "Sensible")", systemImage: "lock.shield.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                    Spacer()
                    Button(uiState.revealSecret ? "Ocultar" : "Mostrar") {
                        uiState.revealSecret.toggle()
                    }
                    .controlSize(.small)
                }
            }

            let displayedText = (item.isSecret && !uiState.revealSecret)
                ? "••••••••••••••••••••••••••••••••"
                : (fullText ?? item.previewText)

            Text(displayedText)
                .font(item.category == .code || item.category == .json
                      ? .system(size: 11.5, design: .monospaced)
                      : .system(size: 12.5))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                )
        }
    }

    @ViewBuilder
    private var imageDetailSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let imageURL = viewModel.imageURL(for: item.imageRelPath),
               let nsImage = NSImage(contentsOf: imageURL) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.1)))
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("Texto reconocido (OCR)", systemImage: "doc.text.viewfinder")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        if item.hasOCRText {
                            Button("Copiar OCR") {
                                viewModel.copyOCRText(item)
                            }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                        }
                    }

                    if let ocr = item.ocrText, !ocr.isEmpty {
                        Text(ocr)
                            .font(.system(size: 12))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text("No se detectó texto en esta imagen o el OCR sigue en proceso.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(4)
            }
        }
    }

    private func metaRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)
            Text(value)
                .font(.caption)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
            Spacer()
        }
    }

    private var storageDescription: String {
        let current = ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .file)
        if item.isCompressed {
            let orig = ByteCountFormatter.string(fromByteCount: Int64(item.originalByteSize), countStyle: .file)
            return "\(current) (LZFSE comprimido desde \(orig))"
        }
        if item.imageIsArchived {
            let orig = ByteCountFormatter.string(fromByteCount: Int64(item.originalByteSize), countStyle: .file)
            return "\(current) (HEIC/JPEG compacto desde \(orig))"
        }
        return current
    }
}
