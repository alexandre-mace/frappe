// Frappe : un son de clavier mécanique à chaque touche. Le module sert l'app autonome et l'app Tray,
// qui regroupe les outils sous une seule icône.
import AppKit
import UniformTypeIdentifiers

/// L'outil, sans élément de barre des menus : l'app qui l'accueille ajoute `menuItems()` à son menu.
public final class FrappeTool: NSObject {
    public var onChange: (() -> Void)?
    /// À l'app hôte de le mettre pendant un appel : le micro du Mac entendrait les touches.
    public var muted = false { didSet { refresh() } }

    private let player = Player()
    private lazy var listener = KeyListener { [weak self] code, down in self?.play(code, down) }
    private var listening = false
    private var packObserver: PackObserver?
    private var permissionTimer: Timer?
    /// Lu par la file de l'écoute.
    private let lock = NSLock()
    private var gain: Float = 0
    /// Le domaine de l'app autonome, pour que le réglage soit le même dans les deux apps.
    private let defaults = UserDefaults(suiteName: "local.frappe") ?? .standard

    public private(set) var enabled: Bool {
        get { defaults.bool(forKey: "enabled") }
        set { defaults.set(newValue, forKey: "enabled") }
    }

    /// Le pack choisi, ou le premier quand il a disparu.
    private var pack: (id: String, name: String)? {
        let packs = Library.packs(), chosen = defaults.string(forKey: "pack")
        return packs.first { $0.id == chosen } ?? packs.first
    }

    /// De 0 à 1.
    private var volume: Double {
        get { defaults.object(forKey: "volume") as? Double ?? 0.5 }
        set { defaults.set(newValue, forKey: "volume") }
    }

    public override init() { super.init() }

    public func start() {
        // Le pack peut changer depuis l'autre app, ou en ligne de commande.
        packObserver = PackObserver(defaults) { [weak self] in self?.packChanged() }
        refresh()
    }

    private func packChanged() {
        guard listening else { return }
        loadPack()
        sample()
    }

    public func toggle() { toggleEnabled() }

    @objc private func toggleEnabled() {
        enabled.toggle()
        if enabled, !KeyListener.allowed { KeyListener.requestAccess() }
        refresh()
        onChange?()
    }

    private func refresh() {
        // Au carré : l'oreille entend alors le curseur monter régulièrement.
        lock.withLock { gain = muted ? 0 : Float(volume * volume) }
        if enabled, !listening {
            listening = KeyListener.allowed && listener.start()
            if listening { loadPack() }
        } else if !enabled, listening {
            listener.stop()
            player.unload()
            listening = false
        }
        // L'autorisation se donne dans les Réglages : l'outil démarre dès qu'elle arrive.
        if enabled, !listening {
            guard permissionTimer == nil else { return }
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        } else {
            permissionTimer?.invalidate()
            permissionTimer = nil
        }
    }

    private func loadPack() {
        if let pack { player.load(Library.folder.appendingPathComponent(pack.id)) }
    }

    private func play(_ code: UInt16, _ down: Bool) {
        let gain = lock.withLock { self.gain }
        if gain > 0 { player.play(code, down: down, volume: gain) }
    }

    /// macOS n'a pas encore autorisé l'écoute du clavier.
    public var needsAccess: Bool { enabled && !listening }

    public var subtitle: String {
        if needsAccess { return "À autoriser : Surveillance de l'entrée" }
        if enabled, muted { return "En silence pendant l'appel" }
        return enabled ? pack?.name ?? "Ajoute un pack de sons" : "Un son à chaque touche"
    }

    public func menuItems() -> [NSMenuItem] {
        let toggle = NSMenuItem(title: "Sons du clavier", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        toggle.state = enabled ? .on : .off
        toggle.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
        toggle.subtitle = subtitle
        return [toggle] + settingsItems()
    }

    /// Le pack et le volume, seulement quand l'outil est actif.
    public func settingsItems() -> [NSMenuItem] {
        let entry = NSMenuItem(title: "Sons du clavier", action: nil, keyEquivalent: "")
        entry.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
        entry.isHidden = !enabled
        entry.submenu = soundsMenu()
        return [entry]
    }

    /// Le pack de sons, le volume et l'autorisation à donner.
    public func soundsMenu() -> NSMenu {
        let choices = NSMenu()
        let current = pack?.id
        for pack in Library.packs() {
            let choice = NSMenuItem(title: pack.name, action: #selector(packChosen(_:)), keyEquivalent: "")
            choice.target = self
            choice.representedObject = pack.id
            choice.state = pack.id == current ? .on : .off
            choices.addItem(choice)
        }
        let add = NSMenuItem(title: "Ajouter un pack de sons…", action: #selector(addPack), keyEquivalent: "")
        add.target = self
        choices.addItem(add)
        choices.addItem(.separator())
        let slider = NSSlider(value: volume, minValue: 0.05, maxValue: 1, target: self, action: #selector(volumeMoved(_:)))
        slider.frame = NSRect(x: 14, y: 4, width: 172, height: 22)
        slider.setAccessibilityLabel("Volume des touches")
        let row = NSMenuItem()
        row.view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 30))
        row.view?.addSubview(slider)
        choices.addItem(row)
        if !listening {
            choices.addItem(.separator())
            let settings = NSMenuItem(title: "Autoriser dans les Réglages…", action: #selector(openSettings), keyEquivalent: "")
            settings.target = self
            choices.addItem(settings)
        }
        return choices
    }

    @objc private func packChosen(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { choose(id) }
    }

    private func choose(_ id: String) {
        // Le même pack, remplacé par un nouveau fichier, est à relire aussi.
        if id == defaults.string(forKey: "pack") { packChanged() }
        defaults.set(id, forKey: "pack")
        onChange?()
    }

    @objc private func addPack() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.zip]
        panel.message = "Choisis un pack téléchargé sur mechvibes.com, en .zip."
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard panel.runModal() == .OK, let zip = panel.url else { return }
        do {
            choose(try Library.add(zip))
        } catch {
            let alert = NSAlert()
            alert.messageText = "Ce pack ne se lit pas"
            alert.informativeText = "Il faut un pack de mechvibes.com, tel que téléchargé."
            alert.runModal()
        }
    }

    @objc private func volumeMoved(_ sender: NSSlider) {
        volume = sender.doubleValue
        refresh()
        // Une touche au relâchement du curseur, pour entendre le réglage.
        if NSApp.currentEvent?.type == .leftMouseUp, listening { sample() }
    }

    private func sample() {
        play(5, true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.play(5, false) }
    }

    @objc private func openSettings() {
        KeyListener.requestAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }
}

/// Prévient quand le pack choisi change, d'où que vienne le changement.
private final class PackObserver: NSObject {
    private let defaults: UserDefaults
    private let onChange: () -> Void
    private var last: String?

    init(_ defaults: UserDefaults, onChange: @escaping () -> Void) {
        self.defaults = defaults
        self.onChange = onChange
        last = defaults.string(forKey: "pack")
        super.init()
        defaults.addObserver(self, forKeyPath: "pack", context: nil)
    }

    deinit { defaults.removeObserver(self, forKeyPath: "pack") }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let pack = defaults.string(forKey: "pack")
            if pack != last {
                last = pack
                onChange()
            }
        }
    }
}
