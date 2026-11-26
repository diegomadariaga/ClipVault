import Carbon
import Foundation

private final class CarbonHotKeyHandles: @unchecked Sendable {
    var hotKeyRef: EventHotKeyRef?
    var eventHandlerRef: EventHandlerRef?

    deinit {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
        }
    }
}

/// Registers global hotkey `⌘⇧V` using Carbon (`RegisterEventHotKey`),
/// which works natively on macOS without requiring Accessibility permissions.
@MainActor
final class GlobalHotKeyManager {
    private let handles = CarbonHotKeyHandles()
    private let onTrigger: @MainActor () -> Void

    private static let hotKeySignature: OSType = 0x434C5654 // "CLVT"
    private static let hotKeyID: UInt32 = 1

    init(onTrigger: @escaping @MainActor () -> Void) {
        self.onTrigger = onTrigger
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            register()
        } else {
            unregister()
        }
    }

    func register() {
        guard handles.hotKeyRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let callback: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hotKeyID
            )
            guard status == noErr,
                  hotKeyID.signature == GlobalHotKeyManager.hotKeySignature,
                  hotKeyID.id == GlobalHotKeyManager.hotKeyID else {
                return OSStatus(eventNotHandledErr)
            }

            let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in
                manager.onTrigger()
            }
            return noErr
        }

        InstallEventHandler(
            GetApplicationEventTarget(),
            callback,
            1,
            &eventType,
            userData,
            &handles.eventHandlerRef
        )

        let id = EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyID)
        // Cmd + Shift + V (kVK_ANSI_V = 9)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_V),
            UInt32(cmdKey | shiftKey),
            id,
            GetApplicationEventTarget(),
            0,
            &handles.hotKeyRef
        )
    }

    func unregister() {
        if let hotKeyRef = handles.hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            handles.hotKeyRef = nil
        }
        if let eventHandlerRef = handles.eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            handles.eventHandlerRef = nil
        }
    }
}
