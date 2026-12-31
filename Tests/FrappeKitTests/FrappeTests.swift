import AVFoundation
import XCTest
@testable import FrappeKit

final class FrappeTests: XCTestCase {
    func testAHeldKeyPlaysOnce() {
        let listener = KeyListener { _, _ in }
        XCTAssertEqual(listener.transition(.keyDown, 0), true)
        XCTAssertNil(listener.transition(.keyDown, 0))
        XCTAssertEqual(listener.transition(.keyUp, 0), false)
        XCTAssertNil(listener.transition(.keyUp, 0))
    }

    func testAModifierFollowsItsOwnSide() {
        let listener = KeyListener { _, _ in }
        let left = CGEventFlags(rawValue: 0x20002), both = CGEventFlags(rawValue: 0x20006)
        XCTAssertEqual(listener.transition(.flagsChanged, 56, left), true)
        XCTAssertEqual(listener.transition(.flagsChanged, 60, both), true)
        XCTAssertEqual(listener.transition(.flagsChanged, 60, left), false)
        XCTAssertEqual(listener.transition(.flagsChanged, 56, []), false)
    }

    /// Déjà tenue quand l'écoute commence : son relâchement n'est pas pris pour un appui.
    func testAModifierHeldBeforehandIsNotInverted() {
        let listener = KeyListener { _, _ in }, held = CGEventFlags(rawValue: 0x20002)
        XCTAssertNil(listener.transition(.flagsChanged, 56, []))
        XCTAssertEqual(listener.transition(.flagsChanged, 56, held), true)
    }

    func testCapsLockPlaysAtEachPress() {
        let listener = KeyListener { _, _ in }
        XCTAssertEqual(listener.transition(.flagsChanged, 57, .maskAlphaShift), true)
        XCTAssertEqual(listener.transition(.flagsChanged, 57, []), true)
    }

    func testTheSoundComesFromTheKeysSide() {
        XCTAssertLessThan(Layout.pan[0]!, 0)
        XCTAssertGreaterThan(Layout.pan[36]!, 0.9)
        XCTAssertNil(Layout.pan[49])
    }

    /// Un extrait avec du silence, la touche qui s'enfonce, puis la touche qui remonte.
    private func makePack(audioFile: String = "son.wav", timing: String = "[[0,200]]") throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8820)!
        buffer.frameLength = 8820
        for channel in 0..<2 {
            for index in 0..<8820 {
                let ms = Double(index) / 44.1
                func knock(_ at: Double, _ level: Double) -> Double { ms < at ? 0 : level * exp(-(ms - at) / 3) * sin(ms * 9) }
                buffer.floatChannelData![channel][index] = Float(knock(40, 0.9) + knock(120, 0.5))
            }
        }
        try AVAudioFile(forWriting: folder.appendingPathComponent("son.wav"), settings: format.settings).write(from: buffer)
        let config = #"{"name":"Essai / 1","audio_file":"\#(audioFile)","definitions":{"KeyA":{"timing":\#(timing)},"Inconnue":{"timing":[[0,200]]},"KeyS":{"timing":[[1e300,-4]]}}}"#
        try Data(config.utf8).write(to: folder.appendingPathComponent("config.json"))
        return folder
    }

    private func peak(_ buffer: AVAudioPCMBuffer, _ range: Range<Int>) -> Float {
        range.map { abs(buffer.floatChannelData![0][$0]) }.max()!
    }

    /// Un seul extrait avec deux chocs : un seul s'entend à l'appui, l'autre au relâchement.
    func testAClipWithTwoKnocksIsSplit() throws {
        let key = try XCTUnwrap(try SoundPack(makePack())[0])
        let up = try XCTUnwrap(key.up)
        XCTAssertEqual(peak(key.down, 0..<240), 0.5, accuracy: 0.02)
        XCTAssertLessThan(peak(key.down, 1440..<Int(key.down.frameLength)), 0.02)
        XCTAssertEqual(peak(up, 0..<240), 0.25, accuracy: 0.02)
        XCTAssertEqual(Double(key.down.frameLength) / 48, 79, accuracy: 3)
    }

    func testASecondClipIsTheRelease() throws {
        let key = try XCTUnwrap(try SoundPack(makePack(timing: "[[0,110],[110,200]]"))[0])
        XCTAssertEqual(Double(key.down.frameLength) / 48, 70, accuracy: 3)
        XCTAssertGreaterThan(peak(try XCTUnwrap(key.up), 0..<240), 0.15)
    }

    /// Le pack d'essai a un choc à 0,9 et un à 0,5, puis un reste très faible.
    func testAFaintPressIsNotFullyRaised() throws {
        let pack = try makePack()
        let config = #"{"name":"Bas","audio_file":"son.wav","definitions":{"KeyA":{"timing":[[0,110]]},"KeyS":{"timing":[[110,200]]},"KeyD":{"timing":[[130,200],[0,110]]}}}"#
        try Data(config.utf8).write(to: pack.appendingPathComponent("config.json"))
        let sounds = try SoundPack(pack)
        func level(_ code: UInt16) -> Float { let down = sounds[code]!.down; return peak(down, 0..<Int(down.frameLength)) }
        XCTAssertEqual(level(0), 0.5, accuracy: 0.02)
        XCTAssertEqual(level(1), 0.5, accuracy: 0.02)
        XCTAssertLessThan(level(2), 0.2)
        // Le relâchement, enregistré bien plus fort, reste sous l'appui.
        let up = try XCTUnwrap(sounds[2]?.up)
        XCTAssertEqual(peak(up, 0..<Int(up.frameLength)), level(2) / 2, accuracy: 0.01)
    }

    /// Une touche que le pack ignore sonne quand même.
    func testAnUnknownKeyBorrowsAnother() throws {
        XCTAssertNotNil(try SoundPack(makePack())[127])
    }

    /// Un zip fait à partir du pack d'essai, avec un autre nom.
    private func makeZip(named name: String) throws -> URL {
        let pack = try makePack(), config = pack.appendingPathComponent("config.json"), zip = try makePack().appendingPathComponent("pack.zip")
        try Data(String(contentsOf: config, encoding: .utf8).replacingOccurrences(of: "Essai / 1", with: name).utf8).write(to: config)
        try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-c", "-k", pack.path, zip.path]).waitUntilExit()
        return zip
    }

    /// Un pack sans nom, ou au nom voisin, n'en efface aucun autre. Le même, rajouté, se remplace.
    func testAddingAPackNeverErasesAnother() throws {
        let library = try makePack().appendingPathComponent("packs")
        for name in ["Oil King+", "Oil King-", "", "Oil King+", "+++", "---"] { _ = try Library.add(makeZip(named: name), to: library) }
        XCTAssertEqual(Library.packs(in: library).map(\.name).sorted(), ["", "+++", "---", "Oil King+", "Oil King-"])
        // Même rangé sous un autre dossier.
        let id = try XCTUnwrap(Library.packs(in: library).first { $0.name == "Oil King-" }).id
        try FileManager.default.moveItem(at: library.appendingPathComponent(id), to: library.appendingPathComponent("ancien"))
        XCTAssertEqual(try Library.add(makeZip(named: "Oil King-"), to: library), "ancien")
    }

    /// La touche `<` a deux noms dans un pack européen : toujours le même son.
    func testTheEuropeanKeyKeepsItsOwnSound() throws {
        let pack = try makePack()
        let config = #"{"name":"ISO","audio_file":"son.wav","definitions":{"Backquote":{"timing":[[100,200]]},"IntlBackslash":{"timing":[[0,200]]}}}"#
        try Data(config.utf8).write(to: pack.appendingPathComponent("config.json"))
        for _ in 0..<10 {
            let sounds = try SoundPack(pack)
            XCTAssertNotNil(sounds[50]?.up)
            XCTAssertNil(sounds[10]?.up)
        }
    }

    /// Un fichier par touche : chacune joue le sien, et tous sont copiés à l'ajout.
    func testEachKeyCanHaveItsOwnFile() throws {
        let pack = try makePack(), library = try makePack().appendingPathComponent("packs")
        try FileManager.default.copyItem(at: pack.appendingPathComponent("son.wav"), to: pack.appendingPathComponent("autre.wav"))
        let config = #"{"name":"Deux","definitions":{"KeyA":{"audio_file":"son.wav","timing":[[0,200]]},"KeyS":{"audio_file":"autre.wav","timing":[[100,200]]}}}"#
        try Data(config.utf8).write(to: pack.appendingPathComponent("config.json"))
        let zip = try makePack().appendingPathComponent("pack.zip")
        try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-c", "-k", pack.path, zip.path]).waitUntilExit()
        let added = library.appendingPathComponent(try Library.add(zip, to: library))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: added.path).sorted(), ["autre.wav", "config.json", "son.wav"])
        let sounds = try SoundPack(added)
        XCTAssertNotNil(sounds[0]?.up)
        XCTAssertNil(sounds[1]?.up)
        try Data(config.replacingOccurrences(of: "autre.wav", with: "../autre.wav").utf8).write(to: pack.appendingPathComponent("config.json"))
        XCTAssertThrowsError(try SoundPack(pack))
    }

    func testAPackCannotReachOutsideItsFolder() throws {
        XCTAssertThrowsError(try SoundPack(makePack(audioFile: "../son.wav")))
    }

    func testAddingAZipKeepsOnlyTheTwoFiles() throws {
        let source = try makePack(), library = try makePack().appendingPathComponent("packs")
        try Data("echo".utf8).write(to: source.appendingPathComponent("script.sh"))
        let zip = library.deletingLastPathComponent().appendingPathComponent("pack.zip")
        let ditto = try Process.run(URL(fileURLWithPath: "/usr/bin/ditto"), arguments: ["-c", "-k", source.path, zip.path])
        ditto.waitUntilExit()
        let id = try Library.add(zip, to: library)
        XCTAssertEqual(id, "pack-Essai---1")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: library.appendingPathComponent(id).path).sorted(), ["config.json", "son.wav"])
        XCTAssertEqual(Library.packs(in: library).map(\.name), ["Essai / 1"])
        XCTAssertThrowsError(try Library.add(source.appendingPathComponent("script.sh"), to: library))
    }

    /// Ce que le Mac jouerait pour une touche, sans passer par ses haut-parleurs.
    private func render(volume: Float, keys: [UInt16] = [0]) throws -> [Float] {
        let player = Player(), format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        try player.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4800)
        player.load(try makePack())
        for key in keys { player.play(key, down: true, volume: volume) }
        player.settle()
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
        XCTAssertEqual(try player.engine.renderOffline(4800, to: buffer), .success)
        return (0..<4800).map { max(abs(buffer.floatChannelData![0][$0]), abs(buffer.floatChannelData![1][$0])) }
    }

    /// Les premières touches ne partent pas plus fort que les suivantes.
    func testTheFirstKeysAreNotLouder() throws {
        let player = Player(), format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        try player.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 9600)
        player.load(try makePack())
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 9600)!
        for key in 1...20 {
            player.play(0, down: true, volume: 0.05)
            player.settle()
            XCTAssertEqual(try player.engine.renderOffline(9600, to: buffer), .success)
            XCTAssertLessThan(peak(buffer, 0..<9600), 0.1, "touche \(key)")
        }
    }

    /// Après une pause, le moteur redémarre : les voix déjà utilisées doivent sonner de nouveau.
    func testTheKeysStillPlayAfterAPause() throws {
        let player = Player(), format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
        try player.engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4800)
        player.load(try makePack())
        for pass in 1...3 {
            for _ in 0..<16 { player.play(0, down: true, volume: 0.2) }
            player.settle()
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800)!
            XCTAssertEqual(try player.engine.renderOffline(4800, to: buffer), .success)
            XCTAssertGreaterThan(peak(buffer, 0..<4800), 0.1, "passe \(pass)")
            player.engine.stop()
        }
    }

    func testTheVolumeGoesWellAboveThePackWithoutClipping() throws {
        let quiet = try render(volume: 0.1).max()!, loud = try render(volume: 1).max()!
        XCTAssertEqual(quiet, 0.12, accuracy: 0.05)
        // Le pack seul plafonne à 0,5.
        XCTAssertGreaterThan(loud, 0.7)
        XCTAssertLessThanOrEqual(loud, 1)
        XCTAssertLessThanOrEqual(try render(volume: 1, keys: [0, 11, 40, 37]).max()!, 1)
        // Le limiteur n'ajoute pas de retard qui s'entende.
        XCTAssertLessThan(try XCTUnwrap(render(volume: 0.2).firstIndex { $0 > 0.05 }), 240)
    }
}
