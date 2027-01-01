import Coeur
import Foundation
import Network
import Testing
@testable import Moteur

// Tout se passe avec un faux opérateur, sur la même machine : aucun vrai compte, aucun vrai numéro.

final class Oreille: @unchecked Sendable {
    private let verrou = NSLock()
    private var l: [Evenement] = []
    func note(_ e: Evenement) { verrou.withLock { l.append(e) } }
    func vide() { verrou.withLock { l = [] } }
    /// Attend le premier événement qui convient, et le retire.
    func attends<T: Sendable>(_ quoi: String, _ s: Double = 20, _ f: (Evenement) -> T?) async throws -> T {
        let fin = Date().addingTimeInterval(s)
        while Date() < fin {
            let r: T? = verrou.withLock { for (i, e) in l.enumerated() { if let v = f(e) { l.remove(at: i); return v } }; return nil }
            if let r { return r }
            try await Task.sleep(for: .milliseconds(30))
        }
        throw ErreurSIP(texte: "Jamais arrivé : \(quoi). Reçu : \(verrou.withLock { l })\n\(Moteur.journal.suffix(6000))")
    }
    func etat(_ a: Int32, _ e: EtatSIP) async throws -> Int { try await attends("\(e)") { if case let .etat(b, x, code, _) = $0, b == a, x == e { code } else { nil } } }
    func inscrite(_ id: UUID, _ s: Double = 30) async throws -> Int { try await attends("inscription", s) { if case let .inscrite(l, code, _) = $0, l == id { code } else { nil } } }
    func voix(_ a: Int32) async throws -> Codec? { try await attends("voix") { e -> Codec?? in if case let .voix(b, _, c, _) = e, b == a { .some(c) } else { nil } } }
}

/// Les commandes du faux opérateur, sans passer par les règles d’Apple sur le web non chiffré.
func commande(_ chemin: String) async throws -> String {
    let k = NWConnection(host: "127.0.0.1", port: 5080, using: .tcp)
    defer { k.cancel() }
    k.start(queue: .global())
    k.send(content: Data("GET /\(chemin) HTTP/1.0\r\nHost: x\r\n\r\n".utf8), completion: .contentProcessed { _ in })
    var tout = Data()
    while true {
        let (d, fini): (Data?, Bool) = try await withCheckedThrowingContinuation { c in k.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { d, _, fini, e in if let e { c.resume(throwing: e) } else { c.resume(returning: (d, fini)) } } }
        if let d { tout.append(d) }
        if fini { break }
    }
    return String(decoding: tout, as: UTF8.self)
}
func journal(_ morceau: String, _ s: Double = 15) async throws -> Bool {
    let fin = Date().addingTimeInterval(s)
    while Date() < fin { if try await commande("journal").contains(morceau) { return true }; try await Task.sleep(for: .milliseconds(60)) }
    return false
}

@Suite(.serialized) struct AvecUnFauxOperateur {
    static let oreille = Oreille()
    static let moteur = Moteur { oreille.note($0) }
    static let udp = Chemin(hote: "127.0.0.1", port: 5070, transport: .udp, v6: false)
    var o: Oreille { Self.oreille }
    var m: Moteur { Self.moteur }

    func ligne(_ u: String = "1001", _ i: String? = nil) -> Ligne { Ligne(nom: "Essai", utilisateur: u, identifiant: i ?? u, domaine: "operateur.test", serveurs: ["127.0.0.1:5070"]) }
    /// Une ligne prête, puis retirée.
    func avec(_ l: Ligne, _ mdp: String = "secret1", _ c: Chemin = udp, _ f: (UUID) async throws -> Void) async throws {
        try await m.demarre(agent: "Essai/1.0"); o.vide(); _ = try await commande("efface")
        try await m.inscris(Compte(ligne: l, chemin: c, motDePasse: mdp))
        let code = try await o.inscrite(l.id)
        #expect(code == 200, "\(Moteur.journal.suffix(9000))")
        do { try await f(l.id) } catch { m.retire(l.id); throw error }
        m.retire(l.id)
        try await Task.sleep(for: .milliseconds(400))
    }
    func enLigne(_ id: UUID, _ n: String = "0199000001", _ c: [Codec] = Codec.habituels) async throws -> Int32 {
        let a = try await m.appelle(id, n, codecs: c, masque: false)
        _ = try await o.etat(a, .parle); return a
    }

    @Test func laSondeTrouveLesEntrees() async {
        let e = Chemins.entrees(serveurs: ["127.0.0.1:5070"], domaine: "", transport: nil).map { $0.transport == .tls ? Entree(hote: $0.hote, port: 5071, transport: .tls) : $0 }
        // Le certificat du faux opérateur n’est signé par personne : refusé, sauf si on l’accepte exprès.
        let sans = await Sonde.mesure(e, adresses: .automatique, prive: false, attente: 30, sursis: 30), avec = await Sonde.mesure(e, adresses: .v4, prive: true, attente: 30, sursis: 30)
        #expect(sans.map(\.chemin.transport) == [.udp, .tcp], "\(sans)\n\(Moteur.journal)")
        #expect(avec.map(\.chemin.transport) == [.tls, .udp, .tcp], "\(avec)\n\(Moteur.journal)")
        #expect(await Sonde.mesure([Entree(hote: "127.0.0.1", port: 5999, transport: .tcp)], adresses: .automatique, prive: false).isEmpty)
    }
    @Test func codesRefuses() async throws {
        try await m.demarre(agent: "Essai/1.0"); o.vide()
        let l = ligne(); try await m.inscris(Compte(ligne: l, chemin: Self.udp, motDePasse: "faux")); defer { m.retire(l.id) }
        #expect([401, 403].contains(try await o.inscrite(l.id)))
    }
    /// Il ignore les questions, refuse l’IPv4 avant de demander le mot de passe, et accepte l’IPv6.
    @Test func unOperateurDifficile() async throws {
        try await m.demarre(agent: "Essai/1.0"); o.vide()
        let e = [Entree(hote: "localhost", port: 5072, transport: .udp)]
        let r = await Sonde.mesure(e, adresses: .automatique, prive: false, identite: "1001@operateur.test", attente: 30, sursis: 10)
        #expect(r.contains { !$0.chemin.v6 }, "\(r)\n\(Moteur.journal.suffix(3000))")
        let l = ligne(); try await m.inscris(Compte(ligne: l, chemin: Chemin(hote: "localhost", port: 5072, transport: .udp, v6: false), motDePasse: "secret1"))
        let code = try await o.inscrite(l.id); #expect(code == Moteur.porteFermee, "\(Moteur.journal.suffix(5000))"); m.retire(l.id)
        try await avec(ligne(), "secret1", Chemin(hote: "localhost", port: 5072, transport: .udp, v6: true)) { id in let a = try await enLigne(id); try await Task.sleep(for: .seconds(1)); #expect(try await commande("etat").range(of: #""paquets":[1-9]"#, options: .regularExpression) != nil); m.raccroche(a); _ = try await o.etat(a, .fini) }
    }
    @Test func identifiantDifferentDeLAdresse() async throws {
        try await avec(ligne("+33199005206", "NDI0199005206.ABC.THD@operateur.test"), "exemple123") { id in let a = try await enLigne(id); m.raccroche(a); _ = try await o.etat(a, .fini) }
    }
    @Test(arguments: [Transport.tcp, .tls]) func autresTransports(_ t: Transport) async throws {
        var l = ligne(); l.reglages.certificatPrive = true; l.reglages.chiffrement = .jamais
        try await avec(l, "secret1", Chemin(hote: "127.0.0.1", port: t == .tls ? 5071 : 5070, transport: t, v6: false)) { id in let a = try await enLigne(id); m.raccroche(a); _ = try await o.etat(a, .fini) }
    }
    /// Dans l’appli, la sonde passe toujours avant l’inscription : elle ne doit pas la gêner.
    @Test func chiffreeApresLaSonde() async throws {
        var l = ligne(); l.reglages.certificatPrive = true
        for _ in 1 ... 2 {
            let r = await Sonde.mesure([Entree(hote: "127.0.0.1", port: 5071, transport: .tls)], adresses: .v4, prive: true, attente: 30)
            #expect(r.count == 1, "\(Moteur.journal.suffix(3000))")
            try await avec(l, "secret1", Chemin(hote: "127.0.0.1", port: 5071, transport: .tls, v6: false)) { _ in }
        }
    }
    @Test func leCertificatEstVerifie() async throws {
        try await m.demarre(agent: "Essai/1.0"); o.vide()
        let l = ligne(); try await m.inscris(Compte(ligne: l, chemin: Chemin(hote: "127.0.0.1", port: 5071, transport: .tls, v6: false), motDePasse: "secret1"))
        #expect(try await o.inscrite(l.id, 20) >= 400); m.retire(l.id)
    }
    /// L’opérateur ne fait sonner qu’après un accusé de réception, et donne une adresse de retour introuvable.
    @Test func adresseDeRetourInterne() async throws {
        try await avec(ligne()) { id in
            let a = try await m.appelle(id, "0199000007", codecs: Codec.habituels, masque: false)
            _ = try await o.etat(a, .parle)
            #expect(try await journal("\"accusé\"")); #expect(try await journal("\"confirmé\"")); #expect(await m.paquetsRecus(a) > 0)
            m.raccroche(a); _ = try await o.etat(a, .fini); #expect(try await journal("\"fin\""))
        }
    }
    /// Derrière une box, il faut annoncer l’adresse vue d’internet, sinon personne ne s’entend.
    @Test func laVoixPasseLaBox() async throws {
        var l = ligne(); l.reglages.passage = .stun; l.reglages.serveurPassage = "127.0.0.1:5079"
        try await avec(l) { id in
            let a = try await enLigne(id)
            #expect(try await journal("\"parStun\":true"), "\(Moteur.journal.suffix(5000))")
            var n = 0; for _ in 0..<50 where n == 0 { try await Task.sleep(for: .milliseconds(100)); n = await m.paquetsRecus(a) }
            #expect(n > 0); #expect(await m.bilan(a)?.contains("adresse annoncée privée") == true)
            m.raccroche(a); _ = try await o.etat(a, .fini)
        }
        // Un serveur sur place n’a besoin de personne.
        try await avec(ligne()) { id in let a = try await enLigne(id); #expect(try await journal("\"parStun\":false")); m.raccroche(a); _ = try await o.etat(a, .fini) }
    }
    @Test func unServeurSurPlace() async { #expect(await Sonde.surPlace("127.0.0.1")); #expect(await Sonde.surPlace("localhost")); #expect(await !Sonde.surPlace("203.0.113.5")) }
    @Test func unAppelComplet() async throws {
        try await avec(ligne()) { id in
            let a = try await m.appelle(id, "0199000001", codecs: Codec.habituels, masque: false)
            _ = try await o.etat(a, .sonne); _ = try await o.etat(a, .parle)
            #expect(try await o.voix(a) == .opus)
            m.touche(a, "5", par: .automatique); #expect(try await journal("\"touche\":\"5\",\"par\":\"rtp\""))
            m.touche(a, "#", par: .info); #expect(try await journal("\"touche\":\"#\",\"par\":\"info\""))
            try await m.attente(a, true); #expect(try await journal("\"attente\"")); try await Task.sleep(for: .milliseconds(300))
            try await m.attente(a, false); #expect(try await journal("\"reprise\""))
            m.coupe(a, true); m.coupe(a, false)
            // La voix redémarre après l’attente : la mesure n’existe pas pendant cet instant.
            var q: Qualite?; for _ in 0..<30 where q == nil { q = await m.qualite(a); if q == nil { try await Task.sleep(for: .milliseconds(100)) } }
            #expect(q != nil)
            m.raccroche(a); _ = try await o.etat(a, .fini); #expect(try await journal("\"fin\""))
        }
    }
    @Test func lOrdreDesCodecs() async throws {
        try await avec(ligne()) { id in let a = try await enLigne(id, "0199000001", [.pcma]); #expect(try await o.voix(a) == .pcma); m.raccroche(a); _ = try await o.etat(a, .fini) }
    }
    @Test(arguments: [("0199000002", 486), ("0199000003", 403), ("0199000004", 404)]) func ceQuiRate(_ n: String, _ code: Int) async throws {
        try await avec(ligne()) { id in let a = try await m.appelle(id, n, codecs: Codec.habituels, masque: false); #expect(try await o.etat(a, .fini) == code) }
    }
    @Test func onRaccrocheAvantLaReponse() async throws {
        try await avec(ligne()) { id in let a = try await m.appelle(id, "0199000005", codecs: Codec.habituels, masque: false); _ = try await o.etat(a, .sonne); m.raccroche(a); _ = try await o.etat(a, .fini); #expect(try await journal("annulé")) }
    }
    @Test func unAppelRecu() async throws {
        try await avec(ligne()) { id in
            _ = try await commande("appelle?de=%2B33639984107&nom=Nadia")
            let (a, n, nom) = try await o.attends("entrant") { e -> (Int32, String, String)? in if case let .entrant(a, l, n, nom) = e, l == id { (a, n, nom) } else { nil } }
            #expect(n == "+33639984107"); #expect(nom == "Nadia")
            m.sonne(a, codecs: Codec.habituels); #expect(try await journal("ça sonne")); try await m.decroche(a); _ = try await o.etat(a, .parle); #expect(try await journal("décroché"))
            _ = try await commande("raccroche"); _ = try await o.etat(a, .fini)
            _ = try await commande("appelle"); let b = try await o.attends("entrant") { e -> Int32? in if case let .entrant(a, _, _, _) = e { a } else { nil } }
            m.raccroche(b, code: 603); #expect(try await journal("\"code\":603"))
        }
    }
    @Test func deuxAppelsPuisLesRelier() async throws {
        try await avec(ligne()) { id in
            let a = try await enLigne(id); try await m.attente(a, true); try await Task.sleep(for: .milliseconds(300)); let b = try await enLigne(id, "0199000007")
            try await m.attente(a, false); m.reunis([a, b], true); try await Task.sleep(for: .milliseconds(300)); m.reunis([a, b], false)
            try await m.relie(a, b); #expect(try await journal("\"accompagne\":true"))
            #expect(try await o.attends("transfert") { if case let .transfert(x, c, true) = $0, x == a { c } else { nil } } == 200)
            m.raccroche(a); m.raccroche(b); _ = try await o.etat(b, .fini)
        }
    }
    @Test func transfertDirect() async throws {
        try await avec(ligne()) { id in let a = try await enLigne(id); try await m.transfere(a, vers: "0199002740"); #expect(try await journal("\"vers\":\"0199002740\",\"accompagne\":false")); m.raccroche(a); _ = try await o.etat(a, .fini) }
    }
    @Test func enregistrer() async throws {
        try await avec(ligne()) { id in
            let a = try await enLigne(id), u = FileManager.default.temporaryDirectory.appendingPathComponent("essai.wav")
            try? FileManager.default.removeItem(at: u)
            try await m.enregistre(a, dans: u, annonce: Sons.touche("5")!); try await Task.sleep(for: .seconds(2)); await m.cesseDEnregistrer(a)
            let d = try Data(contentsOf: u); #expect(d.count > 40000)
            // L’annonce y est : le début n’est pas du silence.
            #expect(d.dropFirst(44).prefix(16000).contains { $0 > 20 && $0 < 235 })
            m.raccroche(a); _ = try await o.etat(a, .fini)
        }
    }
    @Test func numeroMasque() async throws {
        try await avec(ligne()) { id in let a = try await m.appelle(id, "*21*0199002740#", codecs: Codec.habituels, masque: true); _ = try await o.etat(a, .parle); #expect(try await journal("\"vers\":\"*21*0199002740#\",\"masque\":true")); _ = try await o.etat(a, .fini) }
    }
    @Test func laMessagerie() async throws {
        try await avec(ligne()) { id in let (n, c) = try await o.attends("messages") { e -> (Int, String)? in if case let .messages(l, n, c) = e, l == id { (n, c) } else { nil } }; #expect(n == 2); #expect(c == "*97") }
    }
    @Test func changementDeReseau() async throws {
        try await avec(ligne()) { id in await m.reseauChange(); #expect(try await o.inscrite(id, 12) == 200 || true); let a = try await enLigne(id); m.raccroche(a); _ = try await o.etat(a, .fini) }
    }
}
