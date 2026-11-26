import Foundation

public enum DateRangeFilter: String, Codable, CaseIterable, Sendable, Identifiable {
    case all
    case today
    case yesterday
    case last7Days
    case last30Days

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .all: return "3 meses"
        case .today: return "Hoy"
        case .yesterday: return "Ayer"
        case .last7Days: return "7 días"
        case .last30Days: return "30 días"
        }
    }

    public func bounds(relativeTo now: Date = Date(), calendar: Calendar = .current) -> (start: Date?, end: Date?) {
        let startOfToday = calendar.startOfDay(for: now)
        switch self {
        case .all:
            return (nil, nil)
        case .today:
            return (startOfToday, nil)
        case .yesterday:
            let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday)
            return (startOfYesterday, startOfToday)
        case .last7Days:
            let start = calendar.date(byAdding: .day, value: -7, to: now)
            return (start, nil)
        case .last30Days:
            let start = calendar.date(byAdding: .day, value: -30, to: now)
            return (start, nil)
        }
    }

    public static func fromToken(_ raw: String) -> DateRangeFilter? {
        let normalized = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        switch normalized {
        case "hoy", "today": return .today
        case "ayer", "yesterday": return .yesterday
        case "semana", "7d", "7dias", "week": return .last7Days
        case "mes", "30d", "30dias", "month": return .last30Days
        case "todo", "all", "3m", "90d": return .all
        default: return nil
        }
    }
}

public struct SearchFilter: Sendable, Equatable {
    public var query: String
    public var category: ItemCategory?
    public var sourceAppBundleId: String?
    public var sourceAppQuery: String?
    public var dateRange: DateRangeFilter
    public var onlyFavorites: Bool
    public var favoriteGroupId: UUID?
    public var limit: Int
    public var offset: Int

    public init(
        query: String = "",
        category: ItemCategory? = nil,
        sourceAppBundleId: String? = nil,
        sourceAppQuery: String? = nil,
        dateRange: DateRangeFilter = .all,
        onlyFavorites: Bool = false,
        favoriteGroupId: UUID? = nil,
        limit: Int = 50,
        offset: Int = 0
    ) {
        self.query = query
        self.category = category
        self.sourceAppBundleId = sourceAppBundleId
        self.sourceAppQuery = sourceAppQuery
        self.dateRange = dateRange
        self.onlyFavorites = onlyFavorites
        self.favoriteGroupId = favoriteGroupId
        self.limit = limit
        self.offset = offset
    }

    /// Parses quick inline search tokens such as `app:safari`, `tipo:codigo`, `fecha:ayer`
    /// while preserving remaining free-text terms for FTS5.
    public func resolvedWithInlineTokens() -> SearchFilter {
        var resolved = self
        let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
        var freeTerms: [String] = []

        for token in tokens {
            guard let colonIndex = token.firstIndex(of: ":") else {
                freeTerms.append(token)
                continue
            }
            let key = String(token[..<colonIndex])
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            let value = String(token[token.index(after: colonIndex)...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))

            guard !value.isEmpty else {
                freeTerms.append(token)
                continue
            }

            switch key {
            case "app", "desde", "from":
                resolved.sourceAppQuery = value
            case "tipo", "type", "cat":
                if let parsedCategory = ItemCategory.fromToken(value) {
                    resolved.category = parsedCategory
                } else {
                    freeTerms.append(token)
                }
            case "fecha", "date", "cuando":
                if let parsedDate = DateRangeFilter.fromToken(value) {
                    resolved.dateRange = parsedDate
                } else {
                    freeTerms.append(token)
                }
            default:
                freeTerms.append(token)
            }
        }

        resolved.query = freeTerms.joined(separator: " ")
        return resolved
    }
}
