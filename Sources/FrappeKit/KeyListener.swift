// Écoute quelle touche s'enfonce ou remonte, et rien d'autre : aucune lettre n'est lue, gardée ni
// envoyée. macOS ne transmet rien pendant la saisie d'un mot de passe.
import CoreGraphics
import Foundation

final class KeyListener {
    private let onKey: (UInt16, Bool) -> Void
    private var tap: CFMachPort?
    private var loop: CFRunLoop?
    private var pressed: Set<UInt16> = []

    init(onKey: @escaping (UInt16, Bool) -> Void) { self.onKey = onKey }

    static var allowed: Bool { CGPreflightListenEventAccess() }
    static func requestAccess() { CGRequestListenEventAccess() }

    /// Faux quand macOS refuse.
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1.rawValue)) }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask,
            callback: { _, type, event, info in
                Unmanaged<KeyListener>.fromOpaque(info!).takeUnretainedValue().handle(type, event)
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.tap = tap
        // Sa propre file : un menu ouvert ou un calcul de l'app hôte ne retarde pas le son.
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            self?.loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            ready.signal()
            CFRunLoopRun()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        guard let tap, let loop else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        // La boucle finit l'événement en cours avant de s'arrêter : `self` doit lui survivre.
        let done = DispatchSemaphore(value: 0)
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) {
            CFMachPortInvalidate(tap)
            CFRunLoopStop(loop)
            done.signal()
        }
        CFRunLoopWakeUp(loop)
        done.wait()
        self.tap = nil
        self.loop = nil
        pressed = []
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        // macOS coupe une écoute jugée trop lente.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return pressed.removeAll()
        }
        let code = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        if let down = transition(type, code, event.flags) { onKey(code, down) }
    }

    /// Une touche comme Majuscule n'annonce qu'un changement : son sens est dans les drapeaux, un par côté
    /// du clavier (`NX_DEVICELSHIFTKEYMASK` et les autres, IOLLEvent.h).
    private static let modifiers: [UInt16: UInt64] = [
        56: 0x2, 60: 0x4, 59: 0x1, 62: 0x2000, 58: 0x20, 61: 0x40, 55: 0x8, 54: 0x10, 63: 0x800000,
    ]

    /// Vrai pour un appui, faux pour un relâchement, rien pour une touche tenue, qui se répète.
    func transition(_ type: CGEventType, _ code: UInt16, _ flags: CGEventFlags = []) -> Bool? {
        // macOS n'annonce Verr. Maj qu'une fois par appui, jamais son relâchement.
        if type == .flagsChanged, code == 57 { return true }
        let down = type == .flagsChanged ? flags.rawValue & (Self.modifiers[code] ?? 0) != 0 : type == .keyDown
        if down { return pressed.insert(code).inserted ? true : nil }
        return pressed.remove(code) != nil ? false : nil
    }
}
