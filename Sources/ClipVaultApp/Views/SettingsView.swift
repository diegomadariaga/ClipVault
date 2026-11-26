import AppKit
import ClipVaultCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
private final class SettingsUIState: ObservableObject {
    @Published var draft: AppSettings
    @Published var launchAtLogin: Bool
    @Published var optimizationMessage: String? = nil
    @Published var isOptimizing: Bool = false
    @Published var newBundleId: String = ""
    @Published var newPattern: String = ""

    init(settings: AppSettings) {
        self.draft = settings
        self.launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

struct SettingsView: View {
    @ObservedObject var viewModel: HistoryViewModel
    @StateObject private var uiState: SettingsUIState

    init(viewModel: HistoryViewModel) {
        self.viewModel = viewModel
        _uiState = StateObject(wrappedValue: SettingsUIState(settings: viewModel.settings))
    }

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            storageTab
                .tabItem { Label("Almacenamiento", systemImage: "internaldrive") }

            securityTab
                .tabItem { Label("Seguridad", systemImage: "lock.shield") }

            blacklistTab
                .tabItem { Label("Lista Negra", systemImage: "hand.raised") }
        }
        .padding(16)
        .frame(width: 560, height: 480)
        .onChange(of: uiState.draft) { _, newValue in
            viewModel.updateSettings(newValue)
        }
    }

    // MARK: - General

    private var generalTab: some View {
        Form {
            Section("Comportamiento") {
                Toggle("Iniciar ClipVault al arrancar macOS", isOn: $uiState.launchAtLogin)
                    .onChange(of: uiState.launchAtLogin) { _, enabled in
                        updateLaunchAtLogin(enabled)
                    }

                Toggle("Activar atajo de teclado global (⌘⇧V)", isOn: $uiState.draft.enableGlobalShortcut)
                Text("Abre el historial desde cualquier aplicación sin requerir permisos de Accesibilidad. Si lo desactivas, solo se abrirá desde el icono en la barra de menú.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle("Cerrar el menú automáticamente después de copiar", isOn: $uiState.draft.closePopoverOnCopy)
            }

            Section("Permisos de privacidad") {
                VStack(alignment: .leading, spacing: 6) {
                    Label("100% Local-First · Cero telemetría · Cero Accesibilidad", systemImage: "checkmark.shield.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                    Text("ClipVault guarda todo en tu Mac usando SQLite + FTS5. Solo solicita permiso de Automatización en navegadores compatibles (Safari, Chrome, Arc, Brave, Edge) para capturar la URL exacta y detectar ventanas en modo Incógnito.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Storage & Compression

    private var storageTab: some View {
        Form {
            Section("Retención y Compresión Automática") {
                Picker("Retención del historial (Favoritos nunca expiran)", selection: $uiState.draft.retentionDays) {
                    Text("30 días (1 mes)").tag(30)
                    Text("60 días (2 meses)").tag(60)
                    Text("90 días (3 meses)").tag(90)
                    Text("180 días (6 meses)").tag(180)
                }

                Picker("Comprimir textos antiguos (LZFSE sin pérdida)", selection: $uiState.draft.textCompressionAgeDays) {
                    Text("Después de 3 días").tag(3)
                    Text("Después de 7 días").tag(7)
                    Text("Después de 14 días").tag(14)
                    Text("Después de 30 días").tag(30)
                }

                Picker("Compactar imágenes antiguas (HEIC/JPEG)", selection: $uiState.draft.imageCompressionAgeDays) {
                    Text("Después de 7 días").tag(7)
                    Text("Después de 14 días").tag(14)
                    Text("Después de 30 días").tag(30)
                }
            }

            Section("Estadísticas Locales") {
                LabeledContent("Elementos totales", value: "\(viewModel.storageStats.totalItems)")
                LabeledContent("Favoritos protegidos", value: "\(viewModel.storageStats.favoriteItems)")
                LabeledContent("Textos comprimidos (LZFSE)", value: "\(viewModel.storageStats.compressedItems)")
                LabeledContent("Imágenes compactadas (HEIC/JPEG)", value: "\(viewModel.storageStats.archivedImageItems)")
                LabeledContent(
                    "Espacio en disco (SQLite + Imágenes)",
                    value: ByteCountFormatter.string(fromByteCount: viewModel.storageStats.totalDiskBytes, countStyle: .file)
                )
                if viewModel.storageStats.savedBytesByCompression > 0 {
                    LabeledContent(
                        "Espacio ahorrado por compresión",
                        value: ByteCountFormatter.string(fromByteCount: viewModel.storageStats.savedBytesByCompression, countStyle: .file)
                    )
                }

                HStack {
                    Button {
                        uiState.isOptimizing = true
                        Task {
                            let summary = await viewModel.runOptimizationNow()
                            uiState.isOptimizing = false
                            uiState.optimizationMessage = "Listo: \(summary.textsCompressed) textos comprimidos, \(summary.imagesArchived) imágenes compactadas, \(summary.oldItemsPruned) ítems antiguos purgados."
                        }
                    } label: {
                        if uiState.isOptimizing {
                            ProgressView().controlSize(.small)
                        } else {
                            Label("Comprimir y optimizar ahora", systemImage: "sparkles")
                        }
                    }
                    .disabled(uiState.isOptimizing)

                    Spacer()
                }

                if let optimizationMessage = uiState.optimizationMessage {
                    Text(optimizationMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Security & Secrets

    private var securityTab: some View {
        Form {
            Section("Gestores de Contraseñas") {
                Toggle("Ignorar siempre tipos confidenciales de macOS (ConcealedType / TransientType)", isOn: $uiState.draft.respectConcealedPasteboard)
                Text("Respeta el estándar org.nspasteboard.ConcealedType usado por 1Password, Bitwarden, Keychain, KeePassXC y Apple Passwords.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Detección Automática de Secretos (API Keys, Bearer, JWT, Tarjetas)") {
                Picker("Acción al detectar un secreto", selection: $uiState.draft.secretPolicy) {
                    ForEach(SecretPolicy.allCases) { policy in
                        Text(policy.displayName).tag(policy)
                    }
                }
                .pickerStyle(.radioGroup)

                if uiState.draft.secretPolicy == .autoDelete {
                    Stepper(
                        "Auto-eliminar después de \(uiState.draft.secretTTLMinutes) minutos",
                        value: $uiState.draft.secretTTLMinutes,
                        in: 5...180,
                        step: 5
                    )
                    Text("Los secretos temporales se muestran enmascarados en la lista, nunca se indexan en FTS5 y se borran automáticamente al vencer el tiempo.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Blacklist (Apps & Window/URL)

    private var blacklistTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Ignorar navegadores en modo Incógnito / Privado", isOn: $uiState.draft.ignoreIncognitoBrowsers)
                .font(.subheadline.weight(.medium))

            HStack(alignment: .top, spacing: 12) {
                // Apps blacklist
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Apps bloqueadas (Bundle ID)")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Button {
                            pickApplicationForBlacklist()
                        } label: {
                            Label("Elegir .app", systemImage: "plus")
                                .font(.caption)
                        }
                        .controlSize(.small)
                    }

                    HStack(spacing: 4) {
                        TextField("com.ejemplo.app", text: $uiState.newBundleId)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button("Agregar") {
                            let trimmed = uiState.newBundleId.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty && !uiState.draft.blacklistedAppBundleIds.contains(trimmed) {
                                uiState.draft.blacklistedAppBundleIds.append(trimmed)
                                uiState.newBundleId = ""
                            }
                        }
                        .controlSize(.small)
                    }

                    List {
                        ForEach(uiState.draft.blacklistedAppBundleIds, id: \.self) { bundleId in
                            HStack {
                                Text(bundleId)
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    uiState.draft.blacklistedAppBundleIds.removeAll { $0 == bundleId }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    .listStyle(.bordered)
                }

                // Window / URL patterns blacklist
                VStack(alignment: .leading, spacing: 6) {
                    Text("Patrones de ventana o URL bloqueados")
                        .font(.caption.weight(.semibold))

                    HStack(spacing: 4) {
                        TextField("ej. banco, santander, login", text: $uiState.newPattern)
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        Button("Agregar") {
                            let trimmed = uiState.newPattern.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty && !uiState.draft.blacklistedWindowOrURLPatterns.contains(trimmed) {
                                uiState.draft.blacklistedWindowOrURLPatterns.append(trimmed)
                                uiState.newPattern = ""
                            }
                        }
                        .controlSize(.small)
                    }

                    List {
                        ForEach(uiState.draft.blacklistedWindowOrURLPatterns, id: \.self) { pattern in
                            HStack {
                                Text(pattern)
                                    .font(.caption)
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    uiState.draft.blacklistedWindowOrURLPatterns.removeAll { $0 == pattern }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                    .listStyle(.bordered)
                }
            }
        }
    }

    private func pickApplicationForBlacklist() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.prompt = "Bloquear App"

        if panel.runModal() == .OK,
           let url = panel.url,
           let bundle = Bundle(url: url),
           let bundleId = bundle.bundleIdentifier,
           !uiState.draft.blacklistedAppBundleIds.contains(bundleId) {
            uiState.draft.blacklistedAppBundleIds.append(bundleId)
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            uiState.launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
