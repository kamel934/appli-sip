import Coeur
import dnssd
import Foundation
import Network

/// Pose la même petite question à toutes les entrées possibles d’un opérateur, en même temps, et garde celles qui répondent. Bien plus rapide que d’attendre l’échec de chaque inscription.
public enum Sonde {
    public static func mesure(_ entrees: [Entree], adresses: Adresses, prive: Bool, identite: String = "", attente: Double = 4, sursis: Double = 0.7, suivi: (@Sendable (Chemin, Double) -> Void)? = nil) async -> [(chemin: Chemin, delai: Double)] {
        let prefixe = await prefixe()
        let r = await withTaskGroup(of: (Chemin, Double)?.self) { g in
            var enCours = 0
            for e in entrees {
                // Une adresse écrite en chiffres n’a qu’une famille.
                let v4seul = IPv4Address(e.hote) != nil, v6seul = IPv6Address(e.hote) != nil
                for v6 in [false, true] where (adresses == .automatique || (adresses == .v6) == v6) && !(v6 && v4seul) && !(!v6 && v6seul) { enCours += 1; g.addTask { await essaie(e, v6: v6, prive: prive, identite: identite, attente: attente, prefixe: prefixe) } }
            }
            var l: [(chemin: Chemin, delai: Double)] = []
            for await x in g {
                // Les autres ont encore un instant pour répondre, pas plus. Une réponse fausse, `delai` négatif, sonne la fin.
                if let x, x.1 < 0 { break }
                enCours -= 1
                if let x {
                    if l.isEmpty { g.addTask { try? await Task.sleep(for: .seconds(sursis)); return (x.0, -1) } }
                    l.append((x.0, x.1)); suivi?(x.0, x.1)
                }
                if enCours == 0 { break }
            }
            g.cancelAll()
            return l
        }
        return Chemins.range(r)
    }

    /// Le nom à demander peut ne jamais recevoir de réponse : une demi-seconde suffit sur un réseau qui en a besoin.
    private static func prefixe() async -> Data? {
        await withCheckedContinuation { c in
            let u = UneFois<Data?>(c)
            DispatchQueue.global().async { u.rends(prefixeTraduit()) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { u.rends(nil) }
        }
    }

    /// Vrai si ce serveur est sur le même réseau privé que l’iPhone.
    static func surPlace(_ hote: String) async -> Bool {
        await withCheckedContinuation { c in
            let u = UneFois<Bool>(c)
            DispatchQueue.global().async {
                var i = addrinfo(), r: UnsafeMutablePointer<addrinfo>?
                i.ai_socktype = SOCK_DGRAM
                guard getaddrinfo(hote, nil, &i, &r) == 0, let r else { return u.rends(false) }
                defer { freeaddrinfo(r) }
                var n = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                guard getnameinfo(r.pointee.ai_addr, r.pointee.ai_addrlen, &n, socklen_t(n.count), nil, 0, NI_NUMERICHOST) == 0 else { return u.rends(false) }
                u.rends(Chemins.privee(String(decoding: n.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)))
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { u.rends(false) }
        }
    }

    private final class UneFois<T: Sendable>: @unchecked Sendable {
        private let verrou = NSLock()
        private var c: CheckedContinuation<T, Never>?
        init(_ c: CheckedContinuation<T, Never>) { self.c = c }
        func rends(_ v: T) { let k = verrou.withLock { let k = c; c = nil; return k }; k?.resume(returning: v) }
    }

    private static func essaie(_ e: Entree, v6: Bool, prive: Bool, identite: String, attente: Double, prefixe: Data?) async -> (Chemin, Double)? {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: e.port)) else { return nil }
        let p: NWParameters
        switch e.transport {
        case .udp: p = .udp
        case .tcp: p = .tcp
        case .tls:
            let o = NWProtocolTLS.Options()
            if prive { sec_protocol_options_set_verify_block(o.securityProtocolOptions, { _, _, fin in fin(true) }, .global()) }
            p = NWParameters(tls: o)
        }
        (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = v6 ? .v6 : .v4
        let k = NWConnection(host: NWEndpoint.Host(e.hote), port: port, using: p), file = DispatchQueue(label: "sonde"), jeton = UUID().uuidString.prefix(12).lowercased()
        defer { k.cancel() }
        let nom = "\(e.transport.rawValue) \(e.hote):\(e.port) en \(v6 ? "IPv6" : "IPv4")"
        let depart = ContinuousClock.now
        let dis = { @Sendable (quoi: String) in Journal.commun.ajoute("Sonde \(nom), après \(depart.duration(to: .now)) : \(quoi)\n") }
        return await withTaskCancellationHandler { await withCheckedContinuation { c in
            let u = UneFois<(Chemin, Double)?>(c)
            k.stateUpdateHandler = { etat in
                switch etat {
                case .ready:
                    dis("connectée")
                    var local = v6 ? "[::1]:5060" : "127.0.0.1:5060", traduit = false
                    if case let .hostPort(h, n)? = k.currentPath?.localEndpoint { let t = "\(h)".split(separator: "%")[0]; local = (v6 ? "[\(t)]" : "\(t)") + ":\(n.rawValue)" }
                    if v6, let prefixe, case let .hostPort(.ipv6(a), _)? = k.currentPath?.remoteEndpoint { traduit = a.rawValue.prefix(12) == prefixe }
                    let debut = ContinuousClock.now, q = Data(Chemins.question(e, local: local, jeton: String(jeton)).utf8), traduite = traduit
                    k.send(content: q, completion: .contentProcessed { _ in })
                    // Un paquet UDP peut se perdre, et la question rester sans réponse.
                    let suite = identite.isEmpty ? q : Data(Chemins.relance(e, local: local, jeton: String(jeton), identite: identite).utf8)
                    if e.transport == .udp || !identite.isEmpty { file.asyncAfter(deadline: .now() + 0.7) { k.send(content: suite, completion: .contentProcessed { _ in }) } }
                    k.receive(minimumIncompleteLength: 1, maximumLength: 4096) { d, _, _, erreur in
                        let s = debut.duration(to: .now)
                        guard let d, Chemins.estUneReponse(d) else { dis("pas de réponse lisible, \(d?.count ?? 0) octets, \(erreur.map { "\($0)" } ?? "sans erreur")"); return u.rends(nil) }
                        u.rends((Chemin(hote: e.hote, port: e.port, transport: e.transport, v6: v6, traduit: traduite), max(1, Double(s.components.seconds) * 1000 + Double(s.components.attoseconds) / 1e15 - (String(decoding: d, as: UTF8.self).contains("1 REGISTER") ? 700 : 0))))
                    }
                case let .failed(x), let .waiting(x): dis("\(x)"); u.rends(nil)
                case .cancelled: u.rends(nil)
                default: break
                }
            }
            k.start(queue: file)
            file.asyncAfter(deadline: .now() + attente) { dis("fin de l’attente"); u.rends(nil) }
        } } onCancel: { k.cancel() }
    }

    /// Sur un réseau mobile sans IPv4, le début des adresses qui en cachent une.
    private static func prefixeTraduit() -> Data? {
        var i = addrinfo(), r: UnsafeMutablePointer<addrinfo>?
        i.ai_family = AF_INET6; i.ai_socktype = SOCK_STREAM
        guard getaddrinfo("ipv4only.arpa", nil, &i, &r) == 0, let r else { return nil }
        defer { freeaddrinfo(r) }
        guard let a = r.pointee.ai_addr else { return nil }
        return a.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { s in withUnsafeBytes(of: s.pointee.sin6_addr) { Data($0.prefix(12)) } }
    }

    // MARK: Annuaire

    private final class Reponses: @unchecked Sendable { var l: [(rang: UInt16, hote: String, port: Int)] = [] }

    /// Les serveurs que le domaine annonce lui-même, pour les opérateurs qui ne donnent que lui.
    public static func annonces(_ domaine: String) async -> [Entree] {
        guard !domaine.isEmpty, !domaine.contains(":"), domaine.contains(where: \.isLetter), domaine != "localhost" else { return [] }
        return await withTaskGroup(of: [Entree].self) { g in
            for (service, t) in [("_sips._tcp.", Transport.tls), ("_sip._udp.", .udp), ("_sip._tcp.", .tcp)] {
                g.addTask { await Task.detached { cherche(service + domaine).map { Entree(hote: $0.hote, port: $0.port, transport: t) } }.value }
            }
            return await g.reduce(into: []) { $0 += $1 }
        }
    }
    private static func cherche(_ nom: String) -> [(hote: String, port: Int)] {
        let r = Reponses()
        var s: DNSServiceRef?
        let e = DNSServiceQueryRecord(&s, 0x1000, 0, nom, UInt16(kDNSServiceType_SRV), UInt16(kDNSServiceClass_IN), { _, _, _, erreur, _, _, _, taille, donnees, _, ctx in
            guard erreur == 0, let donnees, let ctx, taille > 7 else { return }
            let o = [UInt8](UnsafeRawBufferPointer(start: donnees, count: Int(taille)))
            var hote: [String] = [], i = 6
            while i < o.count, o[i] > 0, i + Int(o[i]) < o.count { hote.append(String(decoding: o[(i + 1)...(i + Int(o[i]))], as: UTF8.self)); i += Int(o[i]) + 1 }
            if !hote.isEmpty { Unmanaged<Reponses>.fromOpaque(ctx).takeUnretainedValue().l.append((UInt16(o[0]) << 8 | UInt16(o[1]), hote.joined(separator: "."), Int(o[4]) << 8 | Int(o[5]))) }
        }, Unmanaged.passUnretained(r).toOpaque())
        guard e == 0, let s else { return [] }
        defer { DNSServiceRefDeallocate(s) }
        var p = pollfd(fd: DNSServiceRefSockFD(s), events: Int16(POLLIN), revents: 0)
        let fin = Date().addingTimeInterval(1.2)
        while r.l.isEmpty, fin.timeIntervalSinceNow > 0, poll(&p, 1, Int32(max(1, fin.timeIntervalSinceNow * 1000))) > 0 { if DNSServiceProcessResult(s) != 0 { break } }
        return withExtendedLifetime(r) { r.l.sorted { $0.rang < $1.rang }.prefix(3).map { ($0.hote, $0.port) } }
    }
}
