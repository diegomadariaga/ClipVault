import Foundation

public enum BlacklistReason: Sendable, Equatable {
    case appBundleId(String)
    case incognitoWindow
    case windowOrURLPattern(String)
}

public enum BlacklistMatcher: Sendable {
    public static func match(context: SourceContext, settings: AppSettings) -> BlacklistReason? {
        if let bundleId = context.bundleId {
            let loweredBundle = bundleId.lowercased()
            for blocked in settings.blacklistedAppBundleIds {
                let normalizedBlocked = blocked.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard !normalizedBlocked.isEmpty else { continue }
                if loweredBundle == normalizedBlocked {
                    return .appBundleId(blocked)
                }
            }
        }

        if settings.ignoreIncognitoBrowsers && context.isIncognito {
            return .incognitoWindow
        }

        let searchableFields = [context.url, context.windowTitle]
            .compactMap { $0?.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current) }
            .filter { !$0.isEmpty }

        guard !searchableFields.isEmpty else { return nil }

        for pattern in settings.blacklistedWindowOrURLPatterns {
            let normalizedPattern = pattern
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            guard !normalizedPattern.isEmpty else { continue }

            for field in searchableFields {
                if field.contains(normalizedPattern) {
                    return .windowOrURLPattern(pattern)
                }
            }
        }

        return nil
    }
}
