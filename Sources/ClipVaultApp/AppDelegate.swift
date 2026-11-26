import AppKit
import ClipVaultCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var settingsWindow: NSWindow?
    private var coordinator: ClipboardCoordinator!
    private var viewModel: HistoryViewModel!
    private var hotKeyManager: GlobalHotKeyManager!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        do {
            coordinator = try ClipboardCoordinator()
        } catch {
            let alert = NSAlert()
            alert.messageText = "No se pudo iniciar ClipVault"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .critical
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        viewModel = HistoryViewModel(coordinator: coordinator)
        viewModel.onRequestClosePopover = { [weak self] in
            self?.closePopover()
        }
        viewModel.onRequestOpenSettings = { [weak self] in
            self?.openSettingsWindow()
        }

        hotKeyManager = GlobalHotKeyManager { [weak self] in
            self?.togglePopover()
        }
        hotKeyManager.setEnabled(coordinator.settings.enableGlobalShortcut)

        coordinator.onSettingsChanged = { [weak self] newSettings in
            self?.hotKeyManager.setEnabled(newSettings.enableGlobalShortcut)
            self?.updateStatusIcon()
        }

        setupStatusItem()
        setupPopover()
        coordinator.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager?.unregister()
        coordinator?.stop()
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        guard let button = statusItem.button else { return }
        button.action = #selector(handleStatusButtonClick(_:))
        button.target = self
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "ClipVault — Historial de Portapapeles"
        updateStatusIcon()
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }
        let symbolName = coordinator.isPaused ? "pause.circle" : "doc.on.clipboard"
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "ClipVault")
        image?.isTemplate = true
        button.image = image
    }

    private func setupPopover() {
        popover = NSPopover()
        popover.contentSize = NSSize(width: 460, height: 600)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    @objc private func handleStatusButtonClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }
        if event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Abrir ClipVault", action: #selector(menuOpenPopover), keyEquivalent: "")

        let pauseTitle = coordinator.isPaused ? "Reanudar captura" : "Pausar captura"
        menu.addItem(withTitle: pauseTitle, action: #selector(menuTogglePause), keyEquivalent: "")

        menu.addItem(.separator())
        menu.addItem(withTitle: "Ajustes…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Salir de ClipVault", action: #selector(menuQuit), keyEquivalent: "q")

        for item in menu.items {
            item.target = self
        }

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenPopover() {
        openPopover()
    }

    @objc private func menuTogglePause() {
        viewModel.togglePaused()
        updateStatusIcon()
    }

    @objc private func menuOpenSettings() {
        openSettingsWindow()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    func togglePopover() {
        if popover.isShown {
            closePopover()
        } else {
            openPopover()
        }
    }

    func openPopover() {
        guard let button = statusItem.button else { return }
        // Lazily instantiate SwiftUI hosting controller only while popover is visible
        if popover.contentViewController == nil {
            let rootView = PopoverRootView(viewModel: viewModel)
            popover.contentViewController = NSHostingController(rootView: rootView)
        }
        viewModel.refreshAll()
        updateStatusIcon()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func closePopover() {
        popover.performClose(nil)
    }

    func popoverDidClose(_ notification: Notification) {
        // Release SwiftUI view hierarchy and thumbnail cache at rest to stay < 30 MB RAM
        viewModel.closeInspection()
        popover.contentViewController = nil
        AppIconCache.shared.clearThumbnails()
        updateStatusIcon()
    }

    func openSettingsWindow() {
        closePopover()
        if settingsWindow == nil {
            let settingsView = SettingsView(viewModel: viewModel)
            let hostingController = NSHostingController(rootView: settingsView)
            let window = NSWindow(contentViewController: hostingController)
            window.title = "Ajustes de ClipVault"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.setContentSize(NSSize(width: 560, height: 480))
            window.center()
            window.isReleasedWhenClosed = false
            self.settingsWindow = window
        }
        viewModel.refreshAll()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
