import AppKit
import Foundation
import UniformTypeIdentifiers

public enum PasteboardPayload: Sendable {
    case text(String)
    case image(Data)
    case files([URL])
}

public struct PasteboardSnapshot: Sendable {
    public let changeCount: Int
    public let typeIdentifiers: [String]
    public let payload: PasteboardPayload
    public let capturedAt: Date

    public init(
        changeCount: Int,
        typeIdentifiers: [String],
        payload: PasteboardPayload,
        capturedAt: Date = Date()
    ) {
        self.changeCount = changeCount
        self.typeIdentifiers = typeIdentifiers
        self.payload = payload
        self.capturedAt = capturedAt
    }
}

/// Lightweight polling monitor for `NSPasteboard.general` using a `DispatchSourceTimer`
/// with leeway to minimize wakeups and keep idle RAM well under 30 MB.
@MainActor
public final class ClipboardMonitor {
    public static let internalCopyPasteboardType = NSPasteboard.PasteboardType("com.herramientasmacos.clipvault.internal")

    private var timer: DispatchSourceTimer?
    private var lastChangeCount: Int
    private var ignoredChangeCount: Int?
    public private(set) var isPaused: Bool = false
    private let onCapture: @MainActor (PasteboardSnapshot) -> Void

    public init(onCapture: @escaping @MainActor (PasteboardSnapshot) -> Void) {
        self.lastChangeCount = NSPasteboard.general.changeCount
        self.onCapture = onCapture
    }

    public func start(intervalMilliseconds: Int = 500) {
        guard timer == nil else { return }
        lastChangeCount = NSPasteboard.general.changeCount

        let source = DispatchSource.makeTimerSource(queue: .main)
        source.schedule(
            deadline: .now() + .milliseconds(intervalMilliseconds),
            repeating: .milliseconds(intervalMilliseconds),
            leeway: .milliseconds(150)
        )
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.pollPasteboard()
            }
        }
        source.resume()
        self.timer = source
    }

    public func stop() {
        timer?.cancel()
        timer = nil
    }

    public func setPaused(_ paused: Bool) {
        isPaused = paused
        if !paused {
            lastChangeCount = NSPasteboard.general.changeCount
        }
    }

    /// Call immediately after ClipVault writes to `NSPasteboard.general` so it won't re-capture itself.
    public func markInternalPasteboardWrite() {
        let current = NSPasteboard.general.changeCount
        ignoredChangeCount = current
        lastChangeCount = current
    }

    private func pollPasteboard() {
        let pb = NSPasteboard.general
        let currentCount = pb.changeCount
        guard currentCount != lastChangeCount else { return }
        lastChangeCount = currentCount

        if isPaused {
            return
        }

        if let ignoredChangeCount, currentCount == ignoredChangeCount {
            self.ignoredChangeCount = nil
            return
        }

        // Collect all pasteboard type identifiers across pasteboard and its items
        var allTypes = Set<String>()
        if let pbTypes = pb.types {
            for t in pbTypes { allTypes.insert(t.rawValue) }
        }
        if let items = pb.pasteboardItems {
            for item in items {
                for t in item.types { allTypes.insert(t.rawValue) }
            }
        }

        if allTypes.contains(Self.internalCopyPasteboardType.rawValue) {
            return
        }

        guard let payload = extractPayload(from: pb) else {
            return
        }

        let snapshot = PasteboardSnapshot(
            changeCount: currentCount,
            typeIdentifiers: Array(allTypes),
            payload: payload,
            capturedAt: Date()
        )
        onCapture(snapshot)
    }

    private func extractPayload(from pb: NSPasteboard) -> PasteboardPayload? {
        // 1. File URLs (checked before image/text because Finder also puts file icon TIFF + filename text)
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return .files(urls)
        }

        let plainText = pb.string(forType: .string)
        let hasMeaningfulText = plainText.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false

        // 2. Image (when there is no meaningful plain text, e.g., screenshots or "Copy Image")
        if !hasMeaningfulText {
            let imageTypes: [NSPasteboard.PasteboardType] = [
                .png,
                NSPasteboard.PasteboardType(UTType.jpeg.identifier),
                NSPasteboard.PasteboardType(UTType.heic.identifier),
                .tiff
            ]
            for type in imageTypes {
                if let data = pb.data(forType: type), !data.isEmpty {
                    return .image(data)
                }
            }
        }

        // 3. Plain text
        if let text = plainText, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .text(text)
        }

        return nil
    }
}
