import AppKit
import ClipVaultCore
import SwiftUI

@MainActor
private final class RowHoverState: ObservableObject {
    @Published var isHovering = false
}

struct ClipboardItemRowView: View {
    let item: ClipboardItem
    let groupName: String?
    @ObservedObject var viewModel: HistoryViewModel

    @StateObject private var hoverState = RowHoverState()

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            leadingVisual

            VStack(alignment: .leading, spacing: 4) {
                if let favoriteTitle = item.favoriteTitle, !favoriteTitle.isEmpty {
                    Text(favoriteTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                }

                contentBody

                metadataLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            trailingActions
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 9)
                .fill(hoverState.isHovering ? Color.accentColor.opacity(0.10) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(
                    item.isSecret ? Color.orange.opacity(0.35) : Color.primary.opacity(hoverState.isHovering ? 0.16 : 0.06),
                    lineWidth: 1
                )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            hoverState.isHovering = hovering
        }
        .onTapGesture {
            viewModel.copyItem(item)
        }
    }

    // MARK: - Leading Visual (Thumbnail / Color Swatch / App Icon)

    @ViewBuilder
    private var leadingVisual: some View {
        if item.category == .image,
           let thumbURL = viewModel.imageURL(for: item.thumbnailRelPath ?? item.imageRelPath),
           let nsImage = AppIconCache.shared.thumbnail(at: thumbURL) {
            Image(nsImage: nsImage)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.1), lineWidth: 1))
        } else if item.category == .color,
                  let parsed = ContentClassifier.parseColor(item.previewText) {
            Circle()
                .fill(Color(red: parsed.red, green: parsed.green, blue: parsed.blue, opacity: parsed.alpha))
                .frame(width: 24, height: 24)
                .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1))
                .padding(.top, 2)
        } else if let appIcon = AppIconCache.shared.icon(forBundleId: item.sourceAppBundleId) {
            Image(nsImage: appIcon)
                .resizable()
                .frame(width: 22, height: 22)
                .padding(.top, 2)
        } else {
            Image(systemName: item.category.systemImage)
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .padding(.top, 2)
        }
    }

    // MARK: - Content Preview

    @ViewBuilder
    private var contentBody: some View {
        if item.isSecret {
            HStack(spacing: 5) {
                Image(systemName: "lock.shield.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                Text(item.previewText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        } else if item.category == .image {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.hasOCRText ? (item.ocrText ?? "Imagen") : "Imagen (procesando OCR…)")
                    .font(.system(size: 12))
                    .foregroundStyle(item.hasOCRText ? .primary : .secondary)
                    .lineLimit(2)
            }
        } else {
            Text(item.previewText)
                .font(item.category == .code || item.category == .json
                      ? .system(size: 11.5, design: .monospaced)
                      : .system(size: 12.5))
                .foregroundStyle(.primary)
                .lineLimit(item.favoriteTitle != nil ? 2 : 3)
        }
    }

    // MARK: - Metadata Line

    private var metadataLine: some View {
        HStack(spacing: 5) {
            Label(item.category.displayName, systemImage: item.category.systemImage)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Capsule().fill(Color.primary.opacity(0.06)))

            if let groupName, item.isFavorite {
                Label(groupName, systemImage: "folder.fill")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            }

            if let appName = item.sourceAppName, !appName.isEmpty {
                Text(appName)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let domain = item.displayDomain {
                Text("· \(domain)")
                    .font(.system(size: 10))
                    .foregroundStyle(.blue.opacity(0.85))
                    .lineLimit(1)
            }

            if item.isCompressed || item.imageIsArchived {
                Image(systemName: "archivebox")
                    .font(.system(size: 9))
                    .foregroundStyle(.tertiary)
                    .help("Comprimido automáticamente para ahorrar espacio")
            }

            if item.isSecret, let expiresAt = item.expiresAt {
                let remainingMin = max(1, Int(ceil(expiresAt.timeIntervalSinceNow / 60)))
                Text("· expira \(remainingMin)m")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.orange)
            } else {
                Text("· \(relativeDateString(item.lastCopiedAt))")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
    }

    // MARK: - Trailing Actions

    private var trailingActions: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 4) {
                if item.category == .image && item.hasOCRText {
                    Button {
                        viewModel.copyOCRText(item)
                    } label: {
                        Label("OCR", systemImage: "doc.text.viewfinder")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help("Copiar texto extraído por OCR")
                }

                // Favorite button + group picker menu
                Menu {
                    if item.isFavorite {
                        Button("Quitar de Favoritos", role: .destructive) {
                            viewModel.toggleFavorite(item)
                        }
                        Divider()
                    }
                    ForEach(viewModel.favoriteGroups) { group in
                        Button {
                            viewModel.updateFavoriteDetails(
                                itemId: item.id,
                                isFavorite: true,
                                groupId: group.id,
                                title: item.favoriteTitle
                            )
                        } label: {
                            HStack {
                                Label(group.name, systemImage: group.icon)
                                if item.isFavorite && item.favoriteGroupId == group.id {
                                    Text("✓")
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: item.isFavorite ? "star.fill" : "star")
                        .font(.system(size: 12))
                        .foregroundStyle(item.isFavorite ? .yellow : .secondary)
                } primaryAction: {
                    viewModel.toggleFavorite(item)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(item.isFavorite ? "Quitar de favoritos (mantén pulsado para cambiar grupo)" : "Agregar a favoritos")
            }

            if hoverState.isHovering {
                HStack(spacing: 6) {
                    Button {
                        viewModel.inspectItem(item)
                    } label: {
                        Image(systemName: "eye")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Ver detalle completo")

                    Button {
                        viewModel.deleteItem(item)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.red.opacity(0.8))
                    }
                    .buttonStyle(.borderless)
                    .help("Eliminar elemento")
                }
            }
        }
    }

    private func relativeDateString(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "es")
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
