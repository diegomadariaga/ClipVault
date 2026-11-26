import AppKit
import Foundation

@MainActor
final class AppIconCache {
    static let shared = AppIconCache()

    private let appIcons = NSCache<NSString, NSImage>()
    private let thumbnails = NSCache<NSString, NSImage>()

    private init() {
        appIcons.countLimit = 32
        thumbnails.countLimit = 40
    }

    func icon(forBundleId bundleId: String?) -> NSImage? {
        guard let bundleId, !bundleId.isEmpty else { return nil }
        let key = bundleId as NSString
        if let cached = appIcons.object(forKey: key) {
            return cached
        }
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) else {
            return nil
        }
        let icon = NSWorkspace.shared.icon(forFile: appURL.path)
        icon.size = NSSize(width: 20, height: 20)
        appIcons.setObject(icon, forKey: key)
        return icon
    }

    func thumbnail(at url: URL) -> NSImage? {
        let key = url.path as NSString
        if let cached = thumbnails.object(forKey: key) {
            return cached
        }
        guard let image = NSImage(contentsOf: url) else {
            return nil
        }
        thumbnails.setObject(image, forKey: key)
        return image
    }

    func clearThumbnails() {
        thumbnails.removeAllObjects()
    }
}
