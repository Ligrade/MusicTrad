import AppKit
import SwiftUI

@main
struct MusicTradApp: App {
    @State private var appState: AppState

    init() {
        _appState = State(initialValue: AppState())
        StatusItemMenu.shared.install()
    }

    var body: some Scene {
        // Bulle des paroles. Fermée, l'app ne fait rien (voir AppState).
        MenuBarExtra("MusicTrad", systemImage: "quote.bubble") {
            MenuBarContentView()
                .environment(appState)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}

/// Clic droit (ou ctrl-clic) sur l'icône de la barre des menus : petit menu Réglages, Quitter.
@MainActor final class StatusItemMenu: NSObject {
    static let shared = StatusItemMenu()
    private var monitor: Any?

    func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
            guard let self, let window = event.window, window.className.contains("StatusBarWindow"),
                  event.type == .rightMouseDown || event.modifierFlags.contains(.control) else { return event }
            self.show(in: window)
            return nil   // la bulle ne s'ouvre pas
        }
    }

    private func show(in window: NSWindow) {
        guard let view = window.contentView else { return }
        let menu = NSMenu()
        let settings = NSMenuItem(title: "Réglages…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quitter MusicTrad", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        let y = view.isFlipped ? view.bounds.maxY + 6 : view.bounds.minY - 6
        menu.popUp(positioning: nil, at: NSPoint(x: view.bounds.minX, y: y), in: view)
    }

    /// Ouvre la fenêtre Réglages via l'élément « Réglages… » du menu de l'app (créé par SwiftUI).
    @objc private func openSettings() {
        NSApp.activate()
        for top in NSApp.mainMenu?.items ?? [] {
            guard let submenu = top.submenu,
                  let index = submenu.items.firstIndex(where: { $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == .command })
            else { continue }
            submenu.performActionForItem(at: index)
            return
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}


