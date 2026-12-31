// L'app autonome : l'outil de FrappeKit dans son propre élément de la barre des menus.
import AppKit
import FrappeKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let frappe = FrappeTool()

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.toolTip = "Frappe"
        frappe.onChange = { [weak self] in self?.refreshIcon() }
        frappe.start()
        refreshIcon()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        frappe.menuItems().forEach(menu.addItem)
        menu.addItem(.separator())
        let login = item("Ouvrir à la connexion", #selector(toggleLoginItem))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(item("Quitter Frappe", #selector(quitClicked)))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        return entry
    }

    @objc private func quitClicked() { NSApp.terminate(nil) }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Impossible de changer l'ouverture à la connexion"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    private func refreshIcon() {
        let image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Frappe")
        image?.isTemplate = true
        statusItem.button?.image = image
        statusItem.button?.appearsDisabled = !frappe.enabled
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
