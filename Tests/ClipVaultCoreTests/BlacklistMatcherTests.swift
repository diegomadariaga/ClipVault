import ClipVaultCore
import Foundation
import Testing

@Suite("BlacklistMatcher Tests")
struct BlacklistMatcherTests {
    @Test("Blocks blacklisted apps, incognito browser windows, and banking URL/title patterns")
    func blacklistRules() {
        let settings = AppSettings()

        // 1Password bundle ID blocked
        let onePasswordCtx = SourceContext(appName: "1Password", bundleId: "com.1password.1password")
        #expect(BlacklistMatcher.match(context: onePasswordCtx, settings: settings) != nil)

        // Chrome Incognito blocked
        let incognitoCtx = SourceContext(
            appName: "Google Chrome",
            bundleId: "com.google.Chrome",
            url: "https://example.com",
            windowTitle: "Example",
            isIncognito: true
        )
        #expect(BlacklistMatcher.match(context: incognitoCtx, settings: settings) == .incognitoWindow)

        // Banking URL blocked
        let bankCtx = SourceContext(
            appName: "Safari",
            bundleId: "com.apple.Safari",
            url: "https://personas.santander.cl/login",
            windowTitle: "Banco Santander",
            isIncognito: false
        )
        #expect(BlacklistMatcher.match(context: bankCtx, settings: settings) != nil)

        // Regular VS Code allowed
        let vscodeCtx = SourceContext(appName: "Visual Studio Code", bundleId: "com.microsoft.VSCode")
        #expect(BlacklistMatcher.match(context: vscodeCtx, settings: settings) == nil)
    }
}
