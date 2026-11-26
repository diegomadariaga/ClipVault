import AppKit
import Foundation

public struct SourceContext: Sendable, Equatable {
    public let appName: String?
    public let bundleId: String?
    public let url: String?
    public let windowTitle: String?
    public let isIncognito: Bool

    public init(
        appName: String? = nil,
        bundleId: String? = nil,
        url: String? = nil,
        windowTitle: String? = nil,
        isIncognito: Bool = false
    ) {
        self.appName = appName
        self.bundleId = bundleId
        self.url = url
        self.windowTitle = windowTitle
        self.isIncognito = isIncognito
    }
}

/// Captures active app identity and (for supported browsers) active tab URL, tab title,
/// and Incognito/Private mode using macOS Automation (AppleEvents) with zero Accessibility
/// or Screen Recording permission prompts.
public actor SourceContextProvider {
    private enum BrowserFamily: Sendable {
        case safari(appName: String)
        case chromium(appName: String)
        case arc(appName: String)
    }

    private static let supportedBrowsers: [String: BrowserFamily] = [
        "com.apple.Safari": .safari(appName: "Safari"),
        "com.apple.SafariTechnologyPreview": .safari(appName: "Safari Technology Preview"),
        "com.google.Chrome": .chromium(appName: "Google Chrome"),
        "com.google.Chrome.canary": .chromium(appName: "Google Chrome Canary"),
        "com.brave.Browser": .chromium(appName: "Brave Browser"),
        "com.microsoft.edgemac": .chromium(appName: "Microsoft Edge"),
        "com.vivaldi.Vivaldi": .chromium(appName: "Vivaldi"),
        "com.operasoftware.Opera": .chromium(appName: "Opera"),
        "org.chromium.Chromium": .chromium(appName: "Chromium"),
        "company.thebrowser.Browser": .arc(appName: "Arc")
    ]

    /// Browsers where the user explicitly denied macOS Automation permission (-1743) in this session.
    private var deniedBundleIds: Set<String> = []
    private let appleScriptQueue = DispatchQueue(label: "com.clipvault.applescript", qos: .utility)

    public init() {}

    public func resetDeniedAutomationCache() {
        deniedBundleIds.removeAll()
    }

    public func captureFrontmostContext() async -> SourceContext {
        let appSnapshot = await MainActor.run { () -> (name: String?, bundleId: String?) in
            let app = NSWorkspace.shared.frontmostApplication
            return (app?.localizedName, app?.bundleIdentifier)
        }

        guard let bundleId = appSnapshot.bundleId else {
            return SourceContext(appName: appSnapshot.name, bundleId: nil)
        }

        guard let browserFamily = Self.supportedBrowsers[bundleId],
              !deniedBundleIds.contains(bundleId) else {
            return SourceContext(appName: appSnapshot.name, bundleId: bundleId)
        }

        let scriptResult = await queryBrowserViaAppleScript(family: browserFamily, bundleId: bundleId)
        if scriptResult.permissionDenied {
            deniedBundleIds.insert(bundleId)
        }

        return SourceContext(
            appName: appSnapshot.name,
            bundleId: bundleId,
            url: scriptResult.url,
            windowTitle: scriptResult.title,
            isIncognito: scriptResult.isIncognito
        )
    }

    private struct BrowserQueryResult: Sendable {
        let url: String?
        let title: String?
        let isIncognito: Bool
        let permissionDenied: Bool
    }

    private func queryBrowserViaAppleScript(family: BrowserFamily, bundleId: String) async -> BrowserQueryResult {
        let scriptSource: String
        switch family {
        case .chromium(let appName):
            scriptSource = """
            tell application "\(appName)"
                if (count of windows) is 0 then return ""
                set wMode to ""
                try
                    set wMode to (mode of front window as text)
                end try
                set tabURL to ""
                set tabTitle to ""
                try
                    set tabURL to (URL of active tab of front window as text)
                end try
                try
                    set tabTitle to (title of active tab of front window as text)
                end try
                return wMode & "|||" & tabURL & "|||" & tabTitle
            end tell
            """
        case .arc(let appName):
            scriptSource = """
            tell application "\(appName)"
                if (count of windows) is 0 then return ""
                set wMode to "normal"
                try
                    if (incognito of front window) is true then set wMode to "incognito"
                end try
                set tabURL to ""
                set tabTitle to ""
                try
                    set tabURL to (URL of active tab of front window as text)
                end try
                try
                    set tabTitle to (title of active tab of front window as text)
                end try
                return wMode & "|||" & tabURL & "|||" & tabTitle
            end tell
            """
        case .safari(let appName):
            scriptSource = """
            tell application "\(appName)"
                if (count of windows) is 0 then return ""
                set tabURL to ""
                set tabTitle to ""
                set wName to ""
                try
                    set tabURL to (URL of current tab of front window as text)
                end try
                try
                    set tabTitle to (name of current tab of front window as text)
                end try
                try
                    set wName to (name of front window as text)
                end try
                return wName & "|||" & tabURL & "|||" & tabTitle
            end tell
            """
        }

        let isSafari: Bool
        if case .safari = family { isSafari = true } else { isSafari = false }

        return await withCheckedContinuation { continuation in
            let resumeOnce = ResumeOnceBox(continuation: continuation)

            // Short timeout so clipboard capture never blocks if browser is busy or showing permission dialog
            appleScriptQueue.asyncAfter(deadline: .now() + .milliseconds(400)) {
                resumeOnce.resume(with: BrowserQueryResult(url: nil, title: nil, isIncognito: false, permissionDenied: false))
            }

            appleScriptQueue.async {
                var errorInfo: NSDictionary?
                let script = NSAppleScript(source: scriptSource)
                let descriptor = script?.executeAndReturnError(&errorInfo)

                if let errorNumber = errorInfo?[NSAppleScript.errorNumber] as? Int, errorNumber == -1743 {
                    resumeOnce.resume(with: BrowserQueryResult(url: nil, title: nil, isIncognito: false, permissionDenied: true))
                    return
                }

                guard let raw = descriptor?.stringValue, !raw.isEmpty else {
                    resumeOnce.resume(with: BrowserQueryResult(url: nil, title: nil, isIncognito: false, permissionDenied: false))
                    return
                }

                let parts = raw.components(separatedBy: "|||")
                let firstField = parts.count > 0 ? parts[0].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                let rawURL = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
                let rawTitle = parts.count > 2 ? parts[2].trimmingCharacters(in: .whitespacesAndNewlines) : ""

                let isIncognito: Bool
                if isSafari {
                    let lowerName = firstField.lowercased()
                    isIncognito = lowerName.contains("private") || lowerName.contains("privad")
                } else {
                    isIncognito = firstField.lowercased() == "incognito" || firstField.lowercased() == "private"
                }

                resumeOnce.resume(
                    with: BrowserQueryResult(
                        url: rawURL.isEmpty ? nil : rawURL,
                        title: rawTitle.isEmpty ? (firstField.isEmpty ? nil : firstField) : rawTitle,
                        isIncognito: isIncognito,
                        permissionDenied: false
                    )
                )
            }
        }
    }
}

private final class ResumeOnceBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?

    init(continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(with value: T) {
        lock.lock()
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: value)
    }
}
