import Foundation
import PJSIP

/// PJSIP veut être appelé depuis un fil qu’il connaît : tout passe par celui-ci, dans l’ordre.
final class Fil: Thread, @unchecked Sendable {
    private let verrou = NSCondition()
    private var file: [@Sendable () -> Void] = []

    override init() { super.init(); name = "SIP"; stackSize = 4 << 20; qualityOfService = .userInitiated }
    override func main() {
        while true {
            verrou.lock()
            while file.isEmpty { verrou.wait() }
            let b = file.removeFirst()
            verrou.unlock()
            autoreleasepool { b() }
        }
    }
    func fais(_ b: @escaping @Sendable () -> Void) { verrou.lock(); file.append(b); verrou.signal(); verrou.unlock() }
}

/// Des textes que PJSIP peut lire tant que cet objet existe.
final class Textes {
    private var l: [UnsafeMutablePointer<CChar>] = []
    func callAsFunction(_ t: String) -> pj_str_t {
        let p = strdup(t)!
        l.append(p)
        return pj_str_t(ptr: p, slen: .init(strlen(p)))
    }
    deinit { for p in l { free(p) } }
}

extension pj_str_t {
    var texte: String {
        guard let ptr, slen > 0 else { return "" }
        return String(decoding: UnsafeRawBufferPointer(start: ptr, count: Int(slen)), as: UTF8.self)
    }
}

/// Certaines structures de PJSIP contiennent leur propre adresse : elles ne doivent jamais bouger.
func fixe<T, R>(_ prepare: (UnsafeMutablePointer<T>) -> Void, _ sers: (UnsafeMutablePointer<T>) throws -> R) rethrows -> R {
    let brut = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.size, alignment: MemoryLayout<T>.alignment)
    memset(brut, 0, MemoryLayout<T>.size)
    let p = brut.bindMemory(to: T.self, capacity: 1)
    defer { brut.deallocate() }
    prepare(p)
    return try sers(p)
}

func raison(_ s: pj_status_t) -> String {
    var b = [CChar](repeating: 0, count: 256)
    return b.withUnsafeMutableBufferPointer { m in pj_strerror(s, m.baseAddress, .init(m.count)).texte }
}

/// Les dernières lignes du journal technique, gardées en mémoire seulement.
final class Journal: @unchecked Sendable {
    static let commun = Journal()
    private let verrou = NSLock()
    private var l: [String] = []
    func ajoute(_ t: String) { verrou.withLock { l.append(t); if l.count > 1500 { l.removeFirst(500) } } }
    var texte: String { verrou.withLock { l.joined() } }
}
