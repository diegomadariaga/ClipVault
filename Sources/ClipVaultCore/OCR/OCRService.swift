import Foundation
import Vision

public enum OCRService: Sendable {
    /// Extracts text from image bytes using Apple Vision (`VNRecognizeTextRequest`)
    /// on a low-priority utility task so UI stays responsive and memory remains minimal.
    public static func recognizeText(from imageData: Data) async -> String? {
        await Task.detached(priority: .utility) {
            autoreleasepool {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.automaticallyDetectsLanguage = true
                request.recognitionLanguages = ["es-ES", "en-US"]

                let handler = VNImageRequestHandler(data: imageData, options: [:])
                do {
                    try handler.perform([request])
                    guard let observations = request.results, !observations.isEmpty else {
                        return nil
                    }
                    let lines = observations.compactMap { observation in
                        observation.topCandidates(1).first?.string
                    }
                    let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    return joined.isEmpty ? nil : joined
                } catch {
                    return nil
                }
            }
        }.value
    }

    public static func recognizeText(at imageURL: URL) async -> String? {
        guard let data = try? Data(contentsOf: imageURL) else { return nil }
        return await recognizeText(from: data)
    }
}
