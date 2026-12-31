// Où se trouve chaque touche : le son vient de la gauche ou de la droite selon sa place. Les codes de
// macOS désignent une touche physique, pas sa lettre : la disposition AZERTY n'y change rien.
enum Layout {
    /// Les rangées d'un clavier de Mac, de gauche à droite, et le décalage de la première touche.
    private static let rows: [(offset: Double, codes: [UInt16])] = [
        (0, [53, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111]),
        (0, [10, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 51]),
        (0.5, [48, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 36]),
        (0.8, [57, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 42]),
        (0.3, [56, 50, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 60]),
        (0, [63, 59, 58, 55]),
        (9.5, [54, 61, 123, 126, 124]),
    ]

    /// De -1 (tout à gauche) à 1 (tout à droite). Une touche inconnue, ou l'espace, sonne au milieu.
    static let pan: [UInt16: Float] = {
        var pan: [UInt16: Float] = [125: 0.8]
        for row in rows {
            for (index, code) in row.codes.enumerated() {
                pan[code] = Float(min(max((row.offset + Double(index)) / 6.5 - 1, -1), 1))
            }
        }
        return pan
    }()

    /// Les noms des touches dans les packs. Un clavier européen a deux touches là où l'américain n'en a
    /// qu'une : elles partagent son enregistrement.
    static let codes: [String: [UInt16]] = {
        var codes: [String: [UInt16]] = ["Backquote": [10, 50], "IntlBackslash": [50], "Enter": [36], "NumpadEnter": [76]]
        func add(_ names: String, _ values: [UInt16]) {
            for (name, code) in zip(names.split(separator: " "), values) { codes[String(name)] = [code] }
        }
        add("Escape F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12", rows[0].codes)
        add("Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0 Minus Equal Backspace", Array(rows[1].codes.dropFirst()))
        add("Tab KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketLeft BracketRight", rows[2].codes)
        add("CapsLock KeyA KeyS KeyD KeyF KeyG KeyH KeyJ KeyK KeyL Semicolon Quote Backslash", rows[3].codes)
        add("KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash ShiftRight", Array(rows[4].codes.dropFirst(2)))
        add("ShiftLeft ControlLeft AltLeft MetaLeft Space MetaRight AltRight ControlRight", [56, 59, 58, 55, 49, 54, 61, 62])
        add("ArrowLeft ArrowDown ArrowUp ArrowRight Delete Home End PageUp PageDown", [123, 125, 126, 124, 117, 115, 119, 116, 121])
        add("Numpad0 Numpad1 Numpad2 Numpad3 Numpad4 Numpad5 Numpad6 Numpad7 Numpad8 Numpad9", [82, 83, 84, 85, 86, 87, 88, 89, 91, 92])
        add("NumpadDecimal NumpadMultiply NumpadAdd NumpadDivide NumpadSubtract NumpadEqual NumLock", [65, 67, 69, 75, 78, 81, 71])
        return codes
    }()
}
