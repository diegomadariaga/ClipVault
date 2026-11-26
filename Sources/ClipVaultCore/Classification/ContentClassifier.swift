import Foundation

public struct ParsedColor: Sendable, Equatable {
    public let red: Double
    public let green: Double
    public let blue: Double
    public let alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

public enum ContentClassifier: Sendable {
    private static let codeAppBundleIds: Set<String> = [
        "com.microsoft.VSCode",
        "com.microsoft.VSCodeInsiders",
        "com.todesktop.230313mzl4w4u92", // Cursor
        "com.apple.dt.Xcode",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty",
        "dev.zed.Zed",
        "com.sublimetext.4",
        "com.sublimetext.3",
        "io.alacritty",
        "net.kovidgoyal.kitty",
        "com.exafunction.windsurf"
    ]

    public static func classify(text: String, sourceBundleId: String? = nil) -> ItemCategory {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .text }

        // 1. Color (HEX, rgb/rgba, hsl/hsla)
        if parseColor(trimmed) != nil {
            return .color
        }

        // 2. URL (single line valid http/https/ftp/mailto)
        if isURL(trimmed) {
            return .url
        }

        // 3. Email
        if isEmail(trimmed) {
            return .email
        }

        // 4. JSON object or array
        if isJSON(trimmed) {
            return .json
        }

        // 5. Code (from known IDE/terminal or strong syntax heuristics)
        if isCode(trimmed, sourceBundleId: sourceBundleId) {
            return .code
        }

        return .text
    }

    public static func isURL(_ text: String) -> Bool {
        guard !text.contains(where: \.isNewline),
              !text.contains(" "),
              text.count <= 2048,
              let components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              ["http", "https", "ftp", "ssh"].contains(scheme),
              let host = components.host,
              !host.isEmpty,
              host.contains(".") || host == "localhost" else {
            return false
        }
        return true
    }

    public static func isEmail(_ text: String) -> Bool {
        guard !text.contains(where: \.isNewline),
              text.count >= 5,
              text.count <= 254 else {
            return false
        }
        let pattern = #"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    public static func isJSON(_ text: String) -> Bool {
        guard (text.hasPrefix("{") && text.hasSuffix("}")) ||
              (text.hasPrefix("[") && text.hasSuffix("]")),
              text.count >= 2,
              text.count <= 512_000,
              let data = text.data(using: .utf8) else {
            return false
        }
        return (try? JSONSerialization.jsonObject(with: data, options: [])) != nil
    }

    public static func isCode(_ text: String, sourceBundleId: String? = nil) -> Bool {
        let fromCodeApp = sourceBundleId.map { bundle in
            codeAppBundleIds.contains(bundle) || bundle.hasPrefix("com.jetbrains.")
        } ?? false

        var score = 0
        if fromCodeApp {
            score += 2
        }

        let strongPatterns = [
            #"(?m)^\s*(import|export|from|package|using|#include)\s+\S+"#,
            #"(?m)^\s*(public|private|internal|fileprivate|static|async|override)?\s*(func|def|fn|class|struct|enum|protocol|interface|type)\s+\w+"#,
            #"(?m)^\s*(const|let|var|val)\s+\w+\s*(=|:)"#,
            #"(?m)^\s*(SELECT|INSERT|UPDATE|DELETE|CREATE TABLE|ALTER TABLE)\b"#,
            #"=>\s*\{|\->\s*\w+"#,
            #"(?m)^\s*(if|for|while|switch|guard|try|catch)\s*[\(\{]"#,
            #"<\w+[^>]*>.*</\w+>"#,
            #"(?m)^\s*(docker|git|swift|npm|pnpm|yarn|cargo|kubectl|curl|python3?|pip3?)\s+\S+"#
        ]

        for pattern in strongPatterns {
            if text.range(of: pattern, options: .regularExpression) != nil {
                score += 2
            }
        }

        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.count >= 2 {
            let indentedLines = lines.filter { $0.hasPrefix("  ") || $0.hasPrefix("\t") }.count
            if indentedLines >= 2 {
                score += 1
            }
        }

        let symbolCount = text.filter { "{}[]();=<>$\\".contains($0) }.count
        if symbolCount >= 4 && Double(symbolCount) / Double(max(text.count, 1)) > 0.04 {
            score += 1
        }

        // From a known IDE/terminal, single-line snippets with code symbols or >= 1 syntax signal count as code
        if fromCodeApp {
            return score >= 3 || (symbolCount >= 3 && lines.count <= 3)
        }
        return score >= 3
    }

    public static func parseColor(_ text: String) -> ParsedColor? {
        guard !text.contains(where: \.isNewline), text.count <= 48 else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // HEX: #RGB, #RGBA, #RRGGBB, #RRGGBBAA
        if trimmed.hasPrefix("#") {
            let hex = String(trimmed.dropFirst())
            guard hex.allSatisfy(\.isHexDigit) else { return nil }
            switch hex.count {
            case 3:
                let chars = Array(hex)
                guard let r = UInt8(String([chars[0], chars[0]]), radix: 16),
                      let g = UInt8(String([chars[1], chars[1]]), radix: 16),
                      let b = UInt8(String([chars[2], chars[2]]), radix: 16) else { return nil }
                return ParsedColor(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
            case 6, 8:
                guard let value = UInt64(hex, radix: 16) else { return nil }
                if hex.count == 6 {
                    let r = Double((value >> 16) & 0xFF) / 255
                    let g = Double((value >> 8) & 0xFF) / 255
                    let b = Double(value & 0xFF) / 255
                    return ParsedColor(red: r, green: g, blue: b)
                } else {
                    let r = Double((value >> 24) & 0xFF) / 255
                    let g = Double((value >> 16) & 0xFF) / 255
                    let b = Double((value >> 8) & 0xFF) / 255
                    let a = Double(value & 0xFF) / 255
                    return ParsedColor(red: r, green: g, blue: b, alpha: a)
                }
            default:
                return nil
            }
        }

        // rgb(r, g, b) / rgba(r, g, b, a)
        let rgbPattern = #"^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([01](?:\.\d+)?|\.\d+))?\s*\)$"#
        if let regex = try? NSRegularExpression(pattern: rgbPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let rRange = Range(match.range(at: 1), in: trimmed),
           let gRange = Range(match.range(at: 2), in: trimmed),
           let bRange = Range(match.range(at: 3), in: trimmed),
           let r = Double(trimmed[rRange]), r <= 255,
           let g = Double(trimmed[gRange]), g <= 255,
           let b = Double(trimmed[bRange]), b <= 255 {
            var a = 1.0
            if match.range(at: 4).location != NSNotFound,
               let aRange = Range(match.range(at: 4), in: trimmed),
               let parsedA = Double(trimmed[aRange]) {
                a = min(max(parsedA, 0), 1)
            }
            return ParsedColor(red: r / 255, green: g / 255, blue: b / 255, alpha: a)
        }

        // hsl(h, s%, l%) / hsla(h, s%, l%, a)
        let hslPattern = #"^hsla?\(\s*(\d{1,3})\s*,\s*(\d{1,3})%\s*,\s*(\d{1,3})%(?:\s*,\s*([01](?:\.\d+)?|\.\d+))?\s*\)$"#
        if let regex = try? NSRegularExpression(pattern: hslPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let hRange = Range(match.range(at: 1), in: trimmed),
           let sRange = Range(match.range(at: 2), in: trimmed),
           let lRange = Range(match.range(at: 3), in: trimmed),
           let h = Double(trimmed[hRange]), h <= 360,
           let s = Double(trimmed[sRange]), s <= 100,
           let l = Double(trimmed[lRange]), l <= 100 {
            var a = 1.0
            if match.range(at: 4).location != NSNotFound,
               let aRange = Range(match.range(at: 4), in: trimmed),
               let parsedA = Double(trimmed[aRange]) {
                a = min(max(parsedA, 0), 1)
            }
            return hslToRGB(h: h, s: s / 100, l: l / 100, a: a)
        }

        return nil
    }

    private static func hslToRGB(h: Double, s: Double, l: Double, a: Double) -> ParsedColor {
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let (r1, g1, b1): (Double, Double, Double)
        switch h {
        case 0..<60: (r1, g1, b1) = (c, x, 0)
        case 60..<120: (r1, g1, b1) = (x, c, 0)
        case 120..<180: (r1, g1, b1) = (0, c, x)
        case 180..<240: (r1, g1, b1) = (0, x, c)
        case 240..<300: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        return ParsedColor(red: r1 + m, green: g1 + m, blue: b1 + m, alpha: a)
    }
}
