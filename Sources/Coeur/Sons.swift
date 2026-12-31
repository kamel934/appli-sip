import Foundation

/// Les sons de l’appli, fabriqués sur place : rien à livrer avec elle.
public enum Sons {
    static let rythme = 16000
    public static let notes: [Character: (Double, Double)] = ["1": (697, 1209), "2": (697, 1336), "3": (697, 1477), "4": (770, 1209), "5": (770, 1336), "6": (770, 1477), "7": (852, 1209), "8": (852, 1336), "9": (852, 1477), "*": (941, 1209), "0": (941, 1336), "#": (941, 1477)]

    /// Des suites de (fréquences, durée) deviennent un fichier son ; aucune fréquence fait un silence.
    public static func fichier(_ suite: [([Double], Double)], force: Double = 0.18) -> Data {
        var e: [Int16] = []
        for (f, s) in suite {
            let n = Int(s * Double(rythme)), bord = min(160, n / 2)
            for i in 0..<n {
                let t = Double(i) / Double(rythme), doux = min(1, Double(min(i, n - 1 - i)) / Double(max(1, bord)))
                e.append(Int16(f.reduce(0) { $0 + sin(2 * .pi * $1 * t) } * force * doux * 32767 / Double(max(1, f.count))))
            }
        }
        return wav(e)
    }
    /// Des échantillons à 16 kHz, dans un fichier que tout le monde sait lire.
    public static func wav(_ e: [Int16]) -> Data {
        var d = Data()
        func mot<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(Data("RIFF".utf8)); mot(UInt32(36 + e.count * 2)); d.append(Data("WAVEfmt ".utf8)); mot(UInt32(16)); mot(UInt16(1)); mot(UInt16(1)); mot(UInt32(rythme)); mot(UInt32(rythme * 2)); mot(UInt16(2)); mot(UInt16(16))
        d.append(Data("data".utf8)); mot(UInt32(e.count * 2)); for x in e { mot(x) }
        return d
    }
    /// La tonalité d’attente française.
    public static var retour: Data { fichier([([440], 1.5), ([], 3.5)]) }
    public static var occupe: Data { fichier([([440], 0.5), ([], 0.5)]) }
    public static var bip: Data { fichier([([425], 0.2), ([], 0.2), ([425], 0.2), ([], 5)], force: 0.1) }
    public static func touche(_ c: Character) -> Data? { notes[c].map { fichier([([$0.0, $0.1], 0.14), ([], 0.04)], force: 0.3) } }
    /// La sonnerie jouée dans l’appli, quand iOS ne peut pas sonner lui-même.
    public static var sonnerie: Data { fichier([([523.25, 1046.5], 0.16), ([659.25, 1318.5], 0.16), ([783.99, 1567.98], 0.32), ([], 0.16), ([659.25, 1318.5], 0.16), ([783.99, 1567.98], 0.44), ([], 1.6)], force: 0.35) }
}
