import AVFoundation
import AudioToolbox
import Coeur
import Observation

/// La voix côté iPhone : le micro, l’écouteur, le haut-parleur, les AirPods.
@Observable final class Son {
    struct Sortie: Identifiable, Hashable { let id: String; let nom: String; let image: String }
    private(set) var sorties: [Sortie] = []
    private(set) var choisie = "iphone"
    @ObservationIgnored private var sonnerie: AVAudioPlayer?
    @ObservationIgnored private var veille: Task<Void, Never>?
    private var session: AVAudioSession { .sharedInstance() }

    init() { veille = Task { [weak self] in for await _ in NotificationCenter.default.notifications(named: AVAudioSession.routeChangeNotification).map({ _ in () }) { self?.relis() } } }

    static var microOuvert: Bool { AVAudioApplication.shared.recordPermission == .granted }
    static func demandeLeMicro() async -> Bool { await AVAudioApplication.requestRecordPermission() }

    /// À faire avant qu’iOS ne donne la parole.
    func prepare() { try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetoothHFP]); try? session.setPreferredIOBufferDuration(0.02); relis() }
    /// Seulement quand iOS ne s’en charge pas lui-même.
    func active(_ oui: Bool) -> Bool { (try? session.setActive(oui, options: oui ? [] : .notifyOthersOnDeactivation)) != nil }

    private static func oreillette(_ t: AVAudioSession.Port) -> Bool { [.bluetoothHFP, .bluetoothLE, .headsetMic, .carAudio, .usbAudio].contains(t) }
    func relis() {
        let sans = (session.availableInputs ?? []).filter { Self.oreillette($0.portType) }
        sorties = [Sortie(id: "iphone", nom: "iPhone", image: "iphone"), Sortie(id: "hp", nom: "Haut-parleur", image: "speaker.wave.2.fill")] + sans.map { Sortie(id: $0.uid, nom: $0.portName, image: $0.portType == .headsetMic ? "headphones" : $0.portType == .carAudio ? "car.fill" : "airpods") }
        let o = session.currentRoute.outputs.first?.portType
        choisie = o == .builtInSpeaker ? "hp" : o == .builtInReceiver || o == nil ? "iphone" : sans.first { x in session.currentRoute.inputs.contains { $0.uid == x.uid } }?.uid ?? sans.first?.uid ?? "iphone"
    }
    func choisis(_ id: String) {
        try? session.overrideOutputAudioPort(id == "hp" ? .speaker : .none)
        let voulu = (session.availableInputs ?? []).first { id == "iphone" || id == "hp" ? $0.portType == .builtInMic : $0.uid == id }
        try? session.setPreferredInput(voulu)
        relis()
    }
    var hautParleur: Bool { choisie == "hp" }

    /// Quand iOS ne peut pas sonner à la place de l’appli.
    func sonne(_ oui: Bool) {
        sonnerie?.stop(); sonnerie = nil
        guard oui else { AudioServicesStopSystemSound(kSystemSoundID_Vibrate); return }
        try? session.setCategory(.soloAmbient); try? session.setActive(true)
        sonnerie = try? AVAudioPlayer(data: Sons.sonnerie); sonnerie?.numberOfLoops = -1; sonnerie?.play()
    }
    /// Le petit son des touches d’iOS.
    static func touche(_ c: Character) { AudioServicesPlaySystemSound(c == "*" ? 1210 : c == "#" ? 1211 : 1200 + SystemSoundID(String(c)) .orZero) }

    /// Une phrase dite par iOS, prête à passer dans l’appel.
    static func phrase(_ t: String) async -> Data? {
        let voix = AVSpeechSynthesizer(), u = AVSpeechUtterance(string: t)
        u.voice = AVSpeechSynthesisVoice(language: "fr-FR")
        let tout = Echantillons()
        let fini: Bool = await withTaskGroup(of: Bool.self) { g in
            g.addTask { @MainActor in
                await withCheckedContinuation { c in
                    let fin = UneFois(c)
                    voix.write(u) { b in
                        guard let p = b as? AVAudioPCMBuffer, p.frameLength > 0 else { return fin.rends() }
                        tout.ajoute(p)
                    }
                }
                return true
            }
            g.addTask { try? await Task.sleep(for: .seconds(5)); return false }
            let r = await g.next() ?? false
            if !r { voix.stopSpeaking(at: .immediate) }
            g.cancelAll()
            return r
        }
        let e = tout.tous
        return fini && e.count > 8000 ? Sons.wav(e) : nil
    }

    /// Un enregistrement brut devient un petit fichier.
    nonisolated static func compresse(_ wav: URL, _ m4a: URL) -> Bool {
        do {
            let e = try AVAudioFile(forReading: wav)
            let s = try AVAudioFile(forWriting: m4a, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: e.fileFormat.sampleRate, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 32000])
            guard let b = AVAudioPCMBuffer(pcmFormat: e.processingFormat, frameCapacity: 16384) else { return false }
            while e.framePosition < e.length { try e.read(into: b); if b.frameLength == 0 { break }; try s.write(from: b) }
            return true
        } catch { return false }
    }
}

private extension Optional where Wrapped == SystemSoundID { var orZero: SystemSoundID { self ?? 0 } }

private nonisolated final class UneFois: @unchecked Sendable {
    private let v = NSLock()
    private var c: CheckedContinuation<Void, Never>?
    init(_ c: CheckedContinuation<Void, Never>) { self.c = c }
    func rends() { let k = v.withLock { let k = c; c = nil; return k }; k?.resume() }
}
/// Ramène ce que dit la voix d’iOS à 16 kHz.
private nonisolated final class Echantillons: @unchecked Sendable {
    private let v = NSLock()
    private var e: [Int16] = []
    private var k: AVAudioConverter?
    private let sortie = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    var tous: [Int16] { v.withLock { e } }
    func ajoute(_ p: AVAudioPCMBuffer) {
        v.withLock {
            if k == nil { k = AVAudioConverter(from: p.format, to: sortie) }
            guard let k, let b = AVAudioPCMBuffer(pcmFormat: sortie, frameCapacity: AVAudioFrameCount(Double(p.frameLength) * 16000 / p.format.sampleRate) + 64) else { return }
            nonisolated(unsafe) var donne = false
            nonisolated(unsafe) let source = p
            k.convert(to: b, error: nil) { _, s in
                if donne { s.pointee = .noDataNow; return nil }
                donne = true; s.pointee = .haveData; return source
            }
            if let c = b.int16ChannelData { e.append(contentsOf: UnsafeBufferPointer(start: c[0], count: Int(b.frameLength))) }
        }
    }
}
