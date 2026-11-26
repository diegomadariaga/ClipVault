import ClipVaultCore
import Foundation
import Testing

@Suite("SecretDetector Tests")
struct SecretDetectorTests {
    @Test("Detects standard macOS ConcealedType and password manager pasteboard types")
    func concealedPasteboardTypes() {
        #expect(SecretDetector.hasConcealedPasteboardType(["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        #expect(SecretDetector.hasConcealedPasteboardType(["org.nspasteboard.TransientType"]))
        #expect(SecretDetector.hasConcealedPasteboardType(["com.agilebits.onepassword"]))
        #expect(!SecretDetector.hasConcealedPasteboardType(["public.utf8-plain-text", "public.html"]))
    }

    @Test("Detects AWS, Stripe, GitHub, Bearer, JWT and PEM private keys")
    func apiKeyAndTokenDetection() {
        // Construct synthetic test fixtures dynamically so static secret scanners do not flag test files.
        let awsKey = ["AKIA", "IOSFODNN7EXAMPLE"].joined()
        let aws = SecretDetector.detect(in: "export AWS_ACCESS_KEY_ID=\(awsKey)")
        #expect(aws?.kind == "AWS Access Key")

        let stripeKey = ["sk", "live", "51H7xYzAbCdEfGhIjKlMnOpQrStUvWxYz"].joined(separator: "_")
        let stripe = SecretDetector.detect(in: stripeKey)
        #expect(stripe?.kind == "Stripe API Key")

        let githubToken = ["ghp", "1234567890abcdefghijklmnopqrstuvwxyz1234"].joined(separator: "_")
        let github = SecretDetector.detect(in: githubToken)
        #expect(github?.kind == "GitHub Token")

        let bearer = SecretDetector.detect(in: "Authorization: Bearer super_secret_token_value_9876543210")
        #expect(bearer?.kind == "Bearer Token")

        let jwt = SecretDetector.detect(in: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U")
        #expect(jwt?.kind == "Token JWT")

        let pemHeader = ["-----BEGIN ", "OPENSSH PRIVATE KEY-----"].joined()
        let pem = SecretDetector.detect(in: "\(pemHeader)\nabc123")
        #expect(pem?.kind == "Clave Privada PEM")
    }

    @Test("Credit card detection validates with Luhn and ignores non-Luhn numbers")
    func creditCardLuhnValidation() {
        // Standard Stripe test Visa card (valid Luhn)
        let validCard = SecretDetector.detect(in: "4242 4242 4242 4242")
        #expect(validCard?.kind == "Tarjeta de Crédito")

        // Invalid checksum (changed last digit from 2 to 3)
        let invalidCard = SecretDetector.detect(in: "4242 4242 4242 4243")
        #expect(invalidCard == nil)

        // Regular prose / normal text should never trigger
        #expect(SecretDetector.detect(in: "Reunión mañana a las 10:30 en oficina 420") == nil)
    }
}
