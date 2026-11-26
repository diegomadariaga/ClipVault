import ClipVaultCore
import Foundation
import Testing

@Suite("ContentClassifier Tests")
struct ContentClassifierTests {
    @Test("Classifies colors, URLs, emails, JSON, code and plain text accurately")
    func classifiesAllTextCategories() {
        #expect(ContentClassifier.classify(text: "#FF5733") == .color)
        #expect(ContentClassifier.classify(text: "rgba(30, 144, 255, 0.8)") == .color)
        #expect(ContentClassifier.classify(text: "hsl(210, 80%, 50%)") == .color)

        #expect(ContentClassifier.classify(text: "https://developer.apple.com/documentation/vision") == .url)
        #expect(ContentClassifier.classify(text: "usuario@empresa.cl") == .email)
        #expect(ContentClassifier.classify(text: "{\"name\":\"ClipVault\",\"local\":true}") == .json)

        let swiftSnippet = """
        import Foundation
        func greet(name: String) -> String {
            return "Hola \\(name)"
        }
        """
        #expect(ContentClassifier.classify(text: swiftSnippet) == .code)

        // Short snippet copied from VS Code is recognized as code
        #expect(ContentClassifier.classify(text: "const total = items.reduce((a, b) => a + b, 0);", sourceBundleId: "com.microsoft.VSCode") == .code)

        #expect(ContentClassifier.classify(text: "Recordar comprar café y pan en la tarde.") == .text)
    }

    @Test("Color parser computes expected RGB channels")
    func colorParsing() throws {
        let parsed = try #require(ContentClassifier.parseColor("#FF8000"))
        #expect(abs(parsed.red - 1.0) < 0.01)
        #expect(abs(parsed.green - (128.0 / 255.0)) < 0.01)
        #expect(abs(parsed.blue - 0.0) < 0.01)
    }
}
