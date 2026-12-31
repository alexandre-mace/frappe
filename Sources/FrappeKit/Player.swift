// Joue les touches avec le moins de retard possible. Tout passe par une seule file.
import AVFoundation
import CoreAudio

final class Player {
    /// Le moteur s'arrête après ce silence : en marche, il empêcherait le Mac de s'endormir.
    static let idle: TimeInterval = 20

    private let queue = DispatchQueue(label: "local.frappe.player", qos: .userInteractive)
    let engine = AVAudioEngine()
    /// Le curseur va jusqu'à deux fois et demie la force du pack. Le limiteur retient alors les crêtes, qui
    /// satureraient ; il est avant le mélangeur final, qui s'adapte seul au casque ou aux haut-parleurs.
    private static let boost: Float = 8
    private let keys = AVAudioMixerNode()
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0))
    private var voices: [AVAudioPlayerNode] = []
    private var next = 0
    private var pack: SoundPack?
    private var stopTimer: DispatchSourceTimer?
    private var observer: NSObjectProtocol?

    init() {
        // Casque branché, écran débranché : le moteur s'arrête de lui-même et se rebranche à la touche suivante.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
                self?.queue.async { self?.engine.stop() }
            }
    }

    deinit { observer.map(NotificationCenter.default.removeObserver) }

    func load(_ folder: URL) {
        queue.async { [self] in
            guard let pack = try? SoundPack(folder) else { return }
            self.pack = pack
            guard voices.isEmpty else { return }
            // De quoi superposer les touches d'une frappe rapide.
            voices = (0..<16).map { _ in AVAudioPlayerNode() }
            let stereo = AVAudioFormat(standardFormatWithSampleRate: SoundPack.format.sampleRate, channels: 2)
            engine.attach(keys)
            engine.attach(limiter)
            engine.connect(keys, to: limiter, format: stereo)
            engine.connect(limiter, to: engine.mainMixerNode, format: stereo)
            for (parameter, value) in [(kLimiterParam_AttackTime, 0.001), (kLimiterParam_DecayTime, 0.02), (kLimiterParam_PreGain, Self.boost)] {
                AudioUnitSetParameter(limiter.audioUnit, parameter, kAudioUnitScope_Global, 0, value, 0)
            }
            for voice in voices {
                engine.attach(voice)
                engine.connect(voice, to: keys, format: SoundPack.format)
            }
        }
    }

    func unload() {
        queue.async { [self] in
            engine.stop()
            stopTimer?.cancel()
            stopTimer = nil
            pack = nil
        }
    }

    /// Attend que tout ce qui est demandé soit fait.
    func settle() { queue.sync {} }

    func play(_ code: UInt16, down: Bool, volume: Float) {
        queue.async { [self] in
            guard let key = pack?[code], let sound = down ? key.down : key.up else { return }
            // Le volume est réglé sur le mélangeur, avant de démarrer : changé sur une voix qui part, il
            // arriverait après le choc, joué trop fort.
            if keys.outputVolume != volume { keys.outputVolume = volume }
            guard wake() else { return }
            let voice = voices[next]
            next = (next + 1) % voices.count
            // Deux frappes ne sont jamais tout à fait aussi fortes.
            voice.volume = Float.random(in: 0.8...1)
            voice.pan = (Layout.pan[code] ?? 0) * 0.45
            voice.scheduleBuffer(sound, at: nil, options: .interrupts)
            if !voice.isPlaying { voice.play() }
        }
    }

    private func wake() -> Bool {
        let timer = stopTimer ?? {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.setEventHandler { [weak self] in self?.engine.stop() }
            timer.resume()
            stopTimer = timer
            return timer
        }()
        timer.schedule(deadline: .now() + Self.idle, leeway: .seconds(2))
        if engine.isRunning { return true }
        // Une voix qui jouait avant l'arrêt se dit encore en lecture, et resterait muette.
        voices.forEach { $0.stop() }
        // Des blocs de 128 échantillons, moins de 3 ms, au lieu de 512.
        if !engine.isInManualRenderingMode, let unit = engine.outputNode.audioUnit {
            var frames: UInt32 = 128
            AudioUnitSetProperty(unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0,
                                 &frames, UInt32(MemoryLayout<UInt32>.size))
        }
        return (try? engine.start()) != nil
    }
}
