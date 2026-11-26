import Foundation

public enum SecretPolicy: String, Codable, CaseIterable, Sendable, Identifiable {
    case autoDelete
    case ignore

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .autoDelete: return "Guardar enmascarado y auto-eliminar"
        case .ignore: return "Ignorar completamente (no guardar)"
        }
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var retentionDays: Int
    public var textCompressionAgeDays: Int
    public var imageCompressionAgeDays: Int
    public var maxTextBytes: Int
    public var maxImageBytes: Int
    public var secretPolicy: SecretPolicy
    public var secretTTLMinutes: Int
    public var respectConcealedPasteboard: Bool
    public var ignoreIncognitoBrowsers: Bool
    public var blacklistedAppBundleIds: [String]
    public var blacklistedWindowOrURLPatterns: [String]
    public var enableGlobalShortcut: Bool
    public var closePopoverOnCopy: Bool

    public init(
        retentionDays: Int = 90,
        textCompressionAgeDays: Int = 7,
        imageCompressionAgeDays: Int = 14,
        maxTextBytes: Int = 5 * 1024 * 1024,
        maxImageBytes: Int = 25 * 1024 * 1024,
        secretPolicy: SecretPolicy = .autoDelete,
        secretTTLMinutes: Int = 30,
        respectConcealedPasteboard: Bool = true,
        ignoreIncognitoBrowsers: Bool = true,
        blacklistedAppBundleIds: [String] = AppSettings.defaultBlacklistedAppBundleIds,
        blacklistedWindowOrURLPatterns: [String] = AppSettings.defaultBlacklistedWindowOrURLPatterns,
        enableGlobalShortcut: Bool = true,
        closePopoverOnCopy: Bool = true
    ) {
        self.retentionDays = retentionDays
        self.textCompressionAgeDays = textCompressionAgeDays
        self.imageCompressionAgeDays = imageCompressionAgeDays
        self.maxTextBytes = maxTextBytes
        self.maxImageBytes = maxImageBytes
        self.secretPolicy = secretPolicy
        self.secretTTLMinutes = secretTTLMinutes
        self.respectConcealedPasteboard = respectConcealedPasteboard
        self.ignoreIncognitoBrowsers = ignoreIncognitoBrowsers
        self.blacklistedAppBundleIds = blacklistedAppBundleIds
        self.blacklistedWindowOrURLPatterns = blacklistedWindowOrURLPatterns
        self.enableGlobalShortcut = enableGlobalShortcut
        self.closePopoverOnCopy = closePopoverOnCopy
    }

    public static let defaultBlacklistedAppBundleIds: [String] = [
        "com.apple.keychainaccess",
        "com.apple.Passwords",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "com.agilebits.onepassword-osx",
        "com.bitwarden.desktop",
        "org.keepassxc.keepassxc",
        "com.dashlane.Dashlane",
        "com.lastpass.LastPass",
        "com.enpass.Enpass"
    ]

    public static let defaultBlacklistedWindowOrURLPatterns: [String] = [
        "banco",
        "santander",
        "bci.cl",
        "bancoestado",
        "bancochile",
        "itau",
        "scotiabank",
        "falabella",
        "paypal",
        "private browsing",
        "navegación privada",
        "navegacion privada",
        "incognito"
    ]

    public static let defaultDirectoryURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("ClipVault", isDirectory: true)
    }()

    public static let defaultFileURL: URL = defaultDirectoryURL.appendingPathComponent("settings.json")

    public static func load(from url: URL = AppSettings.defaultFileURL) -> AppSettings {
        guard let data = try? Data(contentsOf: url) else {
            return AppSettings()
        }
        let decoder = JSONDecoder()
        return (try? decoder.decode(AppSettings.self, from: data)) ?? AppSettings()
    }

    public func save(to url: URL = AppSettings.defaultFileURL) throws {
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        try data.write(to: url, options: .atomic)
    }
}
