// Un pack de sons au format de Mechvibes (https://mechvibes.com) : un ou plusieurs enregistrements, et l'endroit de
// chaque touche dedans. L'app n'en contient aucun : leurs licences varient, et beaucoup sont réservés
// à un usage personnel.
import AVFoundation

public struct SoundPack {
    struct Key { let down: AVAudioPCMBuffer, up: AVAudioPCMBuffer? }

    /// Le format de tous les packs une fois chargés, quel que soit celui du fichier.
    static let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    public let name: String
    private let keys: [UInt16: Key]

    private struct Config: Decodable {
        struct Definition: Decodable {
            let timing: [[Double]]
            /// Certains packs ont un fichier par touche au lieu d'un seul pour toutes.
            let audioFile: String?
            enum CodingKeys: String, CodingKey { case timing, audioFile = "audio_file" }
        }
        let name: String
        let audioFile: String?
        let definitions: [String: Definition]
        enum CodingKeys: String, CodingKey { case name, definitions, audioFile = "audio_file" }
    }

    private struct Cut: Hashable { let file: String, timing: [[Double]] }

    /// La description du pack et les sons qu'elle utilise, à côté d'elle. Un nom qui sortirait du
    /// dossier est refusé.
    private static func read(_ folder: URL) throws -> (config: Config, files: Set<String>) {
        func check(_ name: String) throws {
            guard !name.contains("/"), !name.hasPrefix("."),
                  try folder.appendingPathComponent(name).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        try check("config.json")
        let config = try JSONDecoder().decode(Config.self, from: Data(contentsOf: folder.appendingPathComponent("config.json")))
        let files = Set(config.definitions.values.compactMap { $0.audioFile ?? config.audioFile })
        try files.forEach(check)
        return (config, files)
    }

    /// Les fichiers qui font le pack, et eux seuls.
    static func files(of folder: URL) throws -> Set<String> { try read(folder).files.union(["config.json"]) }

    static func name(at folder: URL) -> String? { try? read(folder).config.name }

    init(_ folder: URL) throws {
        let (config, files) = try Self.read(folder)
        name = config.name
        let samples = try Dictionary(uniqueKeysWithValues: files.map { ($0, try Self.decode(folder.appendingPathComponent($0))) })
        // Beaucoup de touches partagent le même extrait.
        var cuts: [Cut: Key] = [:]
        var keys: [UInt16: Key] = [:]
        // Dans l'ordre : la touche `<` d'un clavier européen a deux noms, et `IntlBackslash`, le vrai, l'emporte.
        for (label, definition) in config.definitions.sorted(by: { $0.key < $1.key }) {
            guard let codes = Layout.codes[label], let file = definition.audioFile ?? config.audioFile, let audio = samples[file],
                  let first = definition.timing.first else { continue }
            let cut = Cut(file: file, timing: definition.timing)
            let key = cuts[cut] ?? Self.cut(audio, first, release: definition.timing.dropFirst().first)
            cuts[cut] = key
            for code in codes { keys[code] = key }
        }
        guard !keys.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        self.keys = keys
        Self.level(Array(cuts.values))
    }

    /// Une touche sans enregistrement prend celui d'une autre, toujours la même.
    subscript(code: UInt16) -> Key? {
        if let key = keys[code] { return key }
        let known = keys.keys.sorted()
        return known.isEmpty ? nil : keys[known[Int(code) % known.count]]
    }

    private static func decode(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0, file.length < 48_000 * 600,
              let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              let converter = AVAudioConverter(from: file.processingFormat, to: format) else { throw CocoaError(.fileReadCorruptFile) }
        try file.read(into: source)
        let capacity = AVAudioFrameCount(Double(file.length) * format.sampleRate / file.processingFormat.sampleRate) + 4096
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)!
        var given = false, failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            status.pointee = given ? .endOfStream : .haveData
            given = true
            return source
        }
        if let failure { throw failure }
        return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
    }

    /// Le choc commence au début du son, sans le silence qui le précède et qui s'entendrait comme un
    /// retard. La plupart des packs n'ont qu'un extrait par touche, avec la descente puis la remontée :
    /// joué d'un bloc, il ferait entendre deux touches. La remontée attend donc le vrai relâchement.
    private static func cut(_ samples: [Float], _ span: [Double], release: [Double]?) -> Key? {
        let step = 48
        func knocks(_ span: [Double]) -> [ArraySlice<Float>] {
            guard span.count == 2 else { return [] }
            let bound = { (ms: Double) in min(Int(ms.isFinite ? min(max(ms, 0), 6e5) * 48 : 0), samples.count) }
            let clip = samples[min(bound(span[0]), bound(span[1]))..<bound(span[1])]
            let levels = stride(from: clip.startIndex, to: clip.endIndex - step, by: step)
                .map { clip[$0..<$0 + step].reduce(0) { max($0, abs($1)) } }
            guard let peak = levels.max(), peak > 0, let first = levels.firstIndex(where: { $0 > peak * 0.12 }) else { return [] }
            var starts = [first]
            // Un autre choc, net : quatre fois plus fort que juste avant.
            for index in levels.indices where index > starts.last! + 25 && levels[index] > peak * 0.25
                && levels[index] > 4 * levels[index - 10..<index - 2].max()! { starts.append(index) }
            let ends = starts.dropFirst().map { $0 - 2 } + [levels.count + 1]
            return zip(starts, ends).map { clip[(clip.startIndex + max($0 - 1, 0) * step)..<min(clip.startIndex + $1 * step, clip.endIndex)] }
        }
        let down = knocks(span), up = release.map(knocks)?.first ?? down.dropFirst().first
        return down.first.map { Key(down: buffer($0), up: up.map(buffer)) }
    }

    private static func buffer(_ samples: ArraySlice<Float>) -> AVAudioPCMBuffer {
        let count = max(samples.count, 1)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
        buffer.frameLength = AVAudioFrameCount(count)
        let data = buffer.floatChannelData![0]
        data[0] = 0
        let fade = min(480, count / 3)
        for (index, sample) in samples.enumerated() {
            data[index] = sample * min(1, Float(count - 1 - index) / Float(max(fade, 1)))
        }
        return buffer
    }

    /// Toutes les touches au même volume, et la remontée au plus moitié moins forte que la descente. Un appui
    /// enregistré bien plus bas que les autres n'est pas remonté en entier : son souffle s'entendrait.
    private static func level(_ keys: [Key]) {
        func peak(_ buffer: AVAudioPCMBuffer) -> Float {
            UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)).reduce(0) { max($0, abs($1)) }
        }
        func scale(_ buffer: AVAudioPCMBuffer, _ gain: Float) {
            for index in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][index] *= gain }
        }
        let loudest = keys.map { peak($0.down) }.max() ?? 0
        for key in keys {
            let press = peak(key.down), gain = 0.5 / max(press, loudest / 3, 1e-6)
            scale(key.down, gain)
            if let up = key.up { scale(up, gain * min(1, 0.5 * press / max(peak(up), 1e-6))) }
        }
    }
}

/// Les packs ajoutés sur ce Mac.
enum Library {
    static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Frappe/Packs", isDirectory: true)

    static func packs(in folder: URL = folder) -> [(id: String, name: String)] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return ids.compactMap { id in SoundPack.name(at: folder.appendingPathComponent(id)).map { (id, $0) } }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Ajoute un pack téléchargé, en .zip. Seuls sa description et ses sons sont gardés, et
    /// seulement s'ils se lisent : rien d'autre du fichier n'est ouvert ni copié.
    static func add(_ zip: URL, to folder: URL = folder) throws -> String {
        let files = FileManager.default
        let work = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: work) }
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, work.path]
        unzip.standardError = FileHandle.nullDevice
        try unzip.run()
        unzip.waitUntilExit()
        let source = try files.subpathsOfDirectory(atPath: work.path)
            .filter { ($0 as NSString).lastPathComponent == "config.json" && !$0.hasPrefix("__MACOSX") }
            .min { $0.count < $1.count }
        guard unzip.terminationStatus == 0, let source else { throw CocoaError(.fileReadCorruptFile) }
        let root = work.appendingPathComponent(source).deletingLastPathComponent()
        let pack = try SoundPack(root)
        // Un pack du même nom est remplacé, un autre jamais. Un dossier n'a jamais un nom vide : il serait
        // alors celui de tous les packs.
        let base = "pack-" + pack.name.prefix(80).map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
        var id = packs(in: folder).first { $0.name == pack.name }?.id ?? base, copy = 2
        while files.fileExists(atPath: folder.appendingPathComponent(id).path), SoundPack.name(at: folder.appendingPathComponent(id)) != pack.name {
            id = "\(base)-\(copy)"
            copy += 1
        }
        let target = folder.appendingPathComponent(id, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let fresh = work.appendingPathComponent("pack-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: fresh, withIntermediateDirectories: true)
        for name in try SoundPack.files(of: root) {
            try files.copyItem(at: root.appendingPathComponent(name), to: fresh.appendingPathComponent(name))
        }
        if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }
        try files.moveItem(at: fresh, to: target)
        return id
    }
}
