import Coeur
import Foundation
import PJSIP

public enum EtatSIP: Sendable { case cherche, sonne, parle, fini }

public enum Evenement: Sendable {
    /// Le code zéro veut dire que la ligne s’est retirée d’elle-même.
    case inscrite(ligne: UUID, code: Int, raison: String)
    case entrant(appel: Int32, ligne: UUID, numero: String, nom: String)
    case etat(appel: Int32, EtatSIP, code: Int, raison: String)
    case voix(appel: Int32, attenteDistante: Bool, codec: Codec?, chiffree: Bool)
    case transfert(appel: Int32, code: Int, fini: Bool)
    case messages(ligne: UUID, nombre: Int, compte: String)
}

public struct ErreurSIP: Error, Sendable { public let texte: String }

/// Tout ce qu’il faut pour inscrire une ligne.
public struct Compte: Sendable {
    public var ligne: Ligne
    public var chemin: Chemin
    public var motDePasse: String
    public var clePassage: String
    public init(ligne: Ligne, chemin: Chemin, motDePasse: String, clePassage: String = "") { self.ligne = ligne; self.chemin = chemin; self.motDePasse = motDePasse; self.clePassage = clePassage }
}

public struct Qualite: Sendable, Equatable {
    /// Aller et retour, en millisecondes.
    public var delai: Int
    /// En pour cent.
    public var perte: Double
}

/// Le moteur d’appel. Il ne sait rien de l’iPhone ni de l’interface.
public final class Moteur: @unchecked Sendable {
    private let fil = Fil()
    fileprivate let dire: @Sendable (Evenement) -> Void
    private let verrou = NSLock()
    /// Protégés par le verrou : les rappels de PJSIP arrivent sur ses propres fils.
    private var comptes: [UUID: pjsua_acc_id] = [:]
    private var muets: Set<Int32> = []
    private var reunis = false
    // Le reste n’est touché que depuis `fil`.
    private var details: [UUID: Compte] = [:]
    private var transports: [String: pjsua_transport_id] = [:]
    private var joueurs: [String: pjsua_player_id] = [:]
    private var bandes: [Int32: pjsua_recorder_id] = [:]
    private var stun: [String] = []
    private var pret = false
    fileprivate nonisolated(unsafe) static weak var courant: Moteur?

    public init(_ dire: @escaping @Sendable (Evenement) -> Void) { self.dire = dire; fil.start() }

    public static var journal: String { Journal.commun.texte }

    private func sur<T: Sendable>(_ b: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in fil.fais { c.resume(with: Result(catching: b)) } }
    }
    private func verifie(_ s: pj_status_t, _ quoi: String) throws {
        guard s != 0 else { return }
        Journal.commun.ajoute("\(quoi) : \(raison(s))\n")
        throw ErreurSIP(texte: "\(quoi) : \(raison(s))")
    }

    // MARK: Démarrer

    public func demarre(agent: String) async throws {
        try await sur { [self] in
            guard !pret else { return }
            Moteur.courant = self
            try verifie(pjsua_create(), "Démarrage")
            let t = Textes()
            try fixe({ pjsua_config_default($0) }) { (c: UnsafeMutablePointer<pjsua_config>) in
                c.pointee.max_calls = 4
                c.pointee.user_agent = t(agent)
                c.pointee.stun_ignore_failure = 1
                c.pointee.cb.on_reg_state2 = surInscription
                c.pointee.cb.on_incoming_call = surEntrant
                c.pointee.cb.on_call_state = surEtat
                c.pointee.cb.on_call_media_state = surVoix
                c.pointee.cb.on_call_transfer_status = surTransfert
                c.pointee.cb.on_mwi_info = surMessages
                try fixe({ pjsua_logging_config_default($0) }) { (l: UnsafeMutablePointer<pjsua_logging_config>) in
                    l.pointee.level = 4; l.pointee.console_level = 4; l.pointee.msg_logging = 1
                    l.pointee.cb = { _, d, n in if let d { Journal.commun.ajoute(String(decoding: UnsafeRawBufferPointer(start: d, count: Int(n)), as: UTF8.self)) } }
                    try fixe({ pjsua_media_config_default($0) }) { (m: UnsafeMutablePointer<pjsua_media_config>) in
                        m.pointee.no_vad = 1
                        m.pointee.ec_tail_len = 200
                        try verifie(pjsua_init(c, l, m), "Réglage")
                    }
                }
            }
            AdresseInterne.installe()
            try verifie(pjsua_start(), "Lancement")
            // Pas de micro tant qu’iOS n’a pas donné la parole à l’appli.
            pjsua_set_null_snd_dev()
            pret = true
        }
    }

    /// iOS a donné ou repris la parole.
    public func micro(_ oui: Bool) {
        fil.fais { [self] in
            guard pret else { return }
            let s = oui ? pjsua_set_snd_dev(-1, -2) : pjsua_set_null_snd_dev()
            if s != 0 { Journal.commun.ajoute("Micro : \(raison(s))\n") }
        }
    }

    // MARK: Lignes

    /// Une entrée par transport, par famille d’adresses et par façon de vérifier le certificat, ouverte seulement quand une ligne en a besoin.
    private func transport(_ c: Chemin, prive: Bool) throws -> pjsua_transport_id {
        let nom = "\(c.transport.rawValue)\(c.v6 ? 6 : 4)\(c.transport == .tls && prive ? "p" : "")"
        if let t = transports[nom] { return t }
        let type: pjsip_transport_type_e = switch (c.transport, c.v6) {
        case (.udp, false): PJSIP_TRANSPORT_UDP
        case (.udp, true): PJSIP_TRANSPORT_UDP6
        case (.tcp, false): PJSIP_TRANSPORT_TCP
        case (.tcp, true): PJSIP_TRANSPORT_TCP6
        case (.tls, false): PJSIP_TRANSPORT_TLS
        case (.tls, true): PJSIP_TRANSPORT_TLS6
        }
        var id: pjsua_transport_id = -1
        try fixe({ pjsua_transport_config_default($0) }) { (t: UnsafeMutablePointer<pjsua_transport_config>) in
            // PJSIP ne vérifie rien si on ne le lui demande pas.
            if c.transport == .tls { t.pointee.tls_setting.verify_server = prive ? 0 : 1 }
            try verifie(pjsua_transport_create(type, t, &id), "Transport \(nom)")
        }
        transports[nom] = id
        return id
    }

    private static func hote(_ h: String) -> String { h.contains(":") ? "[\(h)]" : h }
    /// Quand le serveur porte le nom du domaine, on lui parle directement ; sinon il sert d’intermédiaire.
    private static func direct(_ c: Compte) -> Bool { c.chemin.hote == c.ligne.domaine }
    private static func suite(_ c: Chemin) -> String { c.transport == .udp ? "" : ";transport=" + c.transport.rawValue.lowercased() }
    private static func adresse(_ utilisateur: String, _ c: Compte) -> String {
        "sip:" + (utilisateur.isEmpty ? "" : AdresseSIP.echappe(utilisateur) + "@") + hote(c.ligne.domaine) + (direct(c) ? ":\(c.chemin.port)" + suite(c.chemin) : "")
    }

    /// Un 403 donné avant même de demander le mot de passe : c’est la connexion internet, ou l’adresse de la ligne, qui ne plaît pas.
    public static let porteFermee = 4030

    public func inscris(_ c: Compte) async throws {
        let passages = Chemins.passage(c.ligne.reglages, surPlace: await Sonde.surPlace(c.chemin.hote))
        try await sur { [self] in
            let id = c.ligne.id, r = c.ligne.reglages, t = Textes()
            let tp = try transport(c.chemin, prive: r.certificatPrive)
            // PJSIP n’a qu’une liste pour toutes les lignes : un serveur choisi exprès l’emporte.
            if !passages.isEmpty, stun != passages, stun.isEmpty || passages.count == 1 {
                stun = passages
                var s = passages.map { t($0) }
                pjsua_update_stun_servers(UInt32(s.count), &s, 0)
            }
            try fixe({ pjsua_acc_config_default($0) }) { (a: UnsafeMutablePointer<pjsua_acc_config>) in
                let nom = r.nomAffiche.replacingOccurrences(of: "\"", with: "")
                a.pointee.id = t((nom.isEmpty ? "" : "\"\(nom)\" ") + "<sip:\(AdresseSIP.echappe(c.ligne.utilisateur))@\(Self.hote(c.ligne.domaine))>")
                a.pointee.reg_uri = t(Self.adresse("", c))
                if !Self.direct(c) {
                    a.pointee.proxy_cnt = 1
                    a.pointee.proxy.0 = t("<sip:\(Self.hote(c.chemin.hote)):\(c.chemin.port);lr\(Self.suite(c.chemin))>")
                }
                a.pointee.cred_count = 1
                a.pointee.cred_info.0.realm = t("*")
                a.pointee.cred_info.0.scheme = t("digest")
                a.pointee.cred_info.0.username = t(c.ligne.identifiant)
                a.pointee.cred_info.0.data_type = 0
                a.pointee.cred_info.0.data = t(c.motDePasse)
                a.pointee.transport_id = tp
                a.pointee.register_on_acc_add = 0
                a.pointee.reg_timeout = UInt32(r.duree > 0 ? r.duree : 300)
                a.pointee.reg_first_retry_interval = 5
                a.pointee.reg_retry_interval = 30
                a.pointee.ka_interval = UInt32(r.contact < 0 ? 0 : r.contact == 0 ? 15 : r.contact)
                a.pointee.mwi_enabled = 1
                a.pointee.vid_out_auto_transmit = 0
                a.pointee.ipv6_sip_use = c.chemin.v6 ? PJSUA_IPV6_ENABLED_USE_IPV6_ONLY : PJSUA_IPV6_DISABLED
                a.pointee.ipv6_media_use = c.chemin.v6 ? PJSUA_IPV6_ENABLED_USE_IPV6_ONLY : PJSUA_IPV6_DISABLED
                a.pointee.nat64_opt = c.chemin.traduit ? PJSUA_NAT64_ENABLED : PJSUA_NAT64_DISABLED
                // Proposer le chiffrement de la voix n’a de sens que si les clés passent elles-mêmes dans une connexion chiffrée.
                a.pointee.use_srtp = switch r.chiffrement {
                case .siPossible: c.chemin.transport == .tls ? PJMEDIA_SRTP_OPTIONAL : PJMEDIA_SRTP_DISABLED
                case .toujours: PJMEDIA_SRTP_MANDATORY
                case .jamais: PJMEDIA_SRTP_DISABLED
                }
                a.pointee.srtp_secure_signaling = 0
                a.pointee.sip_stun_use = r.passage == .stun ? PJSUA_STUN_USE_DEFAULT : PJSUA_STUN_USE_DISABLED
                a.pointee.media_stun_use = passages.isEmpty ? PJSUA_STUN_USE_DISABLED : PJSUA_STUN_RETRY_ON_FAILURE
                // À défaut, l’adresse sous laquelle l’opérateur a vu arriver l’inscription.
                a.pointee.allow_sdp_nat_rewrite = r.passage == .rien ? 0 : 1
                if r.passage == .rien { a.pointee.allow_contact_rewrite = 0; a.pointee.allow_via_rewrite = 0 }
                if r.passage == .turn, !r.serveurPassage.isEmpty {
                    a.pointee.ice_cfg_use = PJSUA_ICE_CONFIG_USE_CUSTOM
                    a.pointee.ice_cfg.enable_ice = 1
                    a.pointee.turn_cfg_use = PJSUA_TURN_CONFIG_USE_CUSTOM
                    a.pointee.turn_cfg.enable_turn = 1
                    a.pointee.turn_cfg.turn_server = t(r.serveurPassage)
                    a.pointee.turn_cfg.turn_auth_cred.type = PJ_STUN_AUTH_CRED_STATIC
                    a.pointee.turn_cfg.turn_auth_cred.data.static_cred.realm = t("*")
                    a.pointee.turn_cfg.turn_auth_cred.data.static_cred.username = t(r.comptePassage)
                    a.pointee.turn_cfg.turn_auth_cred.data.static_cred.data_type = PJ_STUN_PASSWD_PLAIN
                    a.pointee.turn_cfg.turn_auth_cred.data.static_cred.data = t(c.clePassage)
                }
                details[id] = c
                if let n = verrou.withLock({ comptes[id] }) {
                    try verifie(pjsua_acc_modify(n, a), "Ligne")
                    pjsua_acc_set_registration(n, 1)
                } else {
                    var n: pjsua_acc_id = -1
                    try verifie(pjsua_acc_add(a, 0, &n), "Ligne")
                    verrou.withLock { comptes[id] = n }
                    try verifie(pjsua_acc_set_registration(n, 1), "Inscription")
                }
            }
        }
    }

    /// Dit à l’opérateur que cet iPhone ne répond plus, sans oublier la ligne.
    public func suspends(_ id: UUID) { fil.fais { [self] in if let n = verrou.withLock({ comptes[id] }) { pjsua_acc_set_registration(n, 0) } } }
    public func retire(_ id: UUID) {
        fil.fais { [self] in
            guard let n = verrou.withLock({ comptes.removeValue(forKey: id) }) else { return }
            details[id] = nil
            pjsua_acc_del(n)
        }
    }
    /// L’iPhone a changé de réseau, ou se réveille : ses anciennes connexions sont mortes.
    public func reseauChange() async {
        try? await sur { [self] in
            guard pret else { return }
            fixe({ pjsua_ip_change_param_default($0) }) { (p: UnsafeMutablePointer<pjsua_ip_change_param>) in _ = pjsua_handle_ip_change(p) }
        }
    }

    // MARK: Appels

    private func codecs(_ l: [Codec]) {
        let t = Textes()
        func regle(_ nom: String, _ n: Int) { var s = t(nom); pjsua_codec_set_priority(&s, .init(n)) }
        for c in Codec.allCases where !l.contains(c) { for n in c.pjsip { regle(n, 0) } }
        regle("speex/32000", 0)
        for (i, c) in l.enumerated() { for n in c.pjsip { regle(n, 250 - i) } }
    }
    public func appelle(_ ligne: UUID, _ numero: String, codecs l: [Codec], masque: Bool) async throws -> Int32 {
        try await sur { [self] in
            guard let c = details[ligne], let n = verrou.withLock({ comptes[ligne] }) else { throw ErreurSIP(texte: "Ligne inconnue") }
            codecs(l)
            let t = Textes()
            var vers = t(Self.adresse(numero, c)), id: pjsua_call_id = -1
            try fixe({ pjsua_call_setting_default($0) }) { (s: UnsafeMutablePointer<pjsua_call_setting>) in
                s.pointee.aud_cnt = 1; s.pointee.vid_cnt = 0; s.pointee.txt_cnt = 0
                try fixe({ pjsua_msg_data_init($0) }) { (m: UnsafeMutablePointer<pjsua_msg_data>) in
                    let sac = pjsua_pool_create("entetes", 512, 512)
                    defer { if let sac { pj_pool_release(sac) } }
                    func entete(_ nom: String, _ valeur: String) {
                        var a = t(nom), b = t(valeur)
                        guard let sac, let h = pjsip_generic_string_hdr_create(sac, &a, &b) else { return }
                        withUnsafeMutablePointer(to: &m.pointee.hdr_list) { pj_list_insert_before($0, h) }
                    }
                    let moi = "<sip:\(AdresseSIP.echappe(c.ligne.utilisateur))@\(Self.hote(c.ligne.domaine))>", presente = c.ligne.reglages.numeroPresente
                    if masque {
                        m.pointee.local_uri = t("\"Anonymous\" <sip:anonymous@anonymous.invalid>")
                        entete("Privacy", "id"); entete("P-Preferred-Identity", moi)
                    } else if !presente.isEmpty { entete("P-Preferred-Identity", "<sip:\(AdresseSIP.echappe(Numeros.net(presente)))@\(Self.hote(c.ligne.domaine))>") }
                    try verifie(pjsua_call_make_call(n, &vers, s, nil, m, &id), "Appel")
                }
            }
            return id
        }
    }
    /// Prévient l’appelant que ça sonne.
    public func sonne(_ a: Int32, codecs l: [Codec]) { fil.fais { [self] in codecs(l); pjsua_call_answer(a, 180, nil, nil) } }
    public func decroche(_ a: Int32) async throws { try await sur { [self] in try verifie(pjsua_call_answer(a, 200, nil, nil), "Réponse") } }
    public func raccroche(_ a: Int32, code: Int = 0) { fil.fais { pjsua_call_hangup(a, .init(code), nil, nil) } }
    public func attente(_ a: Int32, _ oui: Bool) async throws {
        try await sur { [self] in try verifie(oui ? pjsua_call_set_hold(a, nil) : pjsua_call_reinvite(a, 1, nil), "Attente") }
    }
    public func coupe(_ a: Int32, _ oui: Bool) {
        fil.fais { [self] in
            verrou.withLock { if oui { muets.insert(a) } else { muets.remove(a) } }
            branche(a)
        }
    }
    /// Tout le monde s’entend, ou chacun son tour.
    public func reunis(_ l: [Int32], _ oui: Bool) {
        fil.fais { [self] in
            verrou.withLock { reunis = oui }
            for a in l { branche(a) }
            guard !oui else { return }
            let p = l.map(Self.prise).filter { $0 >= 0 }
            for x in p { for y in p where x != y { pjsua_conf_disconnect(x, y) } }
        }
    }
    public func transfere(_ a: Int32, vers numero: String) async throws {
        try await sur { [self] in
            var i = pjsua_call_info()
            try verifie(pjsua_call_get_info(a, &i), "Transfert")
            let t = Textes()
            guard let c = verrou.withLock({ comptes.first { $0.value == i.acc_id }?.key }).flatMap({ details[$0] }) else { throw ErreurSIP(texte: "Ligne inconnue") }
            var v = t("<sip:\(AdresseSIP.echappe(numero))@\(Self.hote(c.ligne.domaine))>")
            try verifie(pjsua_call_xfer(a, &v, nil), "Transfert")
        }
    }
    /// Met en relation les deux personnes déjà en ligne.
    public func relie(_ a: Int32, _ b: Int32) async throws { try await sur { [self] in try verifie(pjsua_call_xfer_replaces(a, b, 1, nil), "Transfert") } }

    /// Envoie une touche. En automatique : dans la voix si l’opérateur le sait, sinon par un message.
    public func touche(_ a: Int32, _ k: Character, par mode: Touches) {
        fil.fais { [self] in
            if mode == .son { if let d = Sons.touche(k) { joue("touche", d, vers: [Self.prise(a)], boucle: false) }; return }
            let t = Textes()
            func envoie(_ m: pjsua_dtmf_method) -> pj_status_t {
                var p = pjsua_call_send_dtmf_param()
                pjsua_call_send_dtmf_param_default(&p)
                p.method = m; p.digits = t(String(k))
                return pjsua_call_send_dtmf(a, &p)
            }
            if mode == .info || (envoie(PJSUA_DTMF_METHOD_RFC2833) != 0 && mode == .automatique) { _ = envoie(PJSUA_DTMF_METHOD_SIP_INFO) }
        }
    }

    // MARK: Voix

    fileprivate static func prise(_ a: Int32) -> pjsua_conf_port_id {
        var i = pjsua_call_info()
        return pjsua_call_get_info(a, &i) == 0 ? i.conf_slot : -1
    }
    /// Relie un appel au micro et au haut-parleur, et aux autres si l’on est réunis.
    fileprivate func branche(_ a: Int32) {
        var i = pjsua_call_info()
        guard pjsua_call_get_info(a, &i) == 0, i.conf_slot >= 0, i.media_status == PJSUA_CALL_MEDIA_ACTIVE || i.media_status == PJSUA_CALL_MEDIA_REMOTE_HOLD else { return }
        let (muet, ensemble) = verrou.withLock { (muets.contains(a), reunis) }
        pjsua_conf_connect(i.conf_slot, 0)
        if muet { pjsua_conf_disconnect(0, i.conf_slot) } else { pjsua_conf_connect(0, i.conf_slot) }
        guard ensemble else { return }
        for b in 0..<Int32(4) where b != a && pjsua_call_is_active(b) != 0 {
            let p = Self.prise(b)
            if p >= 0 { pjsua_conf_connect(p, i.conf_slot); pjsua_conf_connect(i.conf_slot, p) }
        }
    }

    private func arrete(_ nom: String) { if let j = joueurs.removeValue(forKey: nom) { pjsua_player_destroy(j) } }
    private func joue(_ nom: String, _ d: Data, vers prises: [pjsua_conf_port_id], boucle: Bool) {
        arrete(nom)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("son-\(nom).wav"), t = Textes()
        guard (try? d.write(to: u)) != nil else { return }
        var f = t(u.path), id: pjsua_player_id = -1
        guard pjsua_player_create(&f, boucle ? 0 : 1, &id) == 0 else { return }
        joueurs[nom] = id
        for p in prises where p >= 0 { pjsua_conf_connect(pjsua_player_get_conf_port(id), p) }
    }
    /// La tonalité que l’on entend pendant que ça sonne chez l’autre, ou le bip d’un deuxième appel.
    public func tonalite(_ d: Data?) { fil.fais { [self] in if let d { joue("tonalite", d, vers: [0], boucle: true) } else { arrete("tonalite") } } }

    /// Enregistre les deux voix. L’annonce est jouée à tout le monde, et figure elle-même dans l’enregistrement.
    public func enregistre(_ a: Int32, dans u: URL, annonce: Data) async throws {
        try await sur { [self] in
            let p = Self.prise(a), t = Textes()
            guard p >= 0 else { throw ErreurSIP(texte: "Pas de voix") }
            var f = t(u.path), id: pjsua_recorder_id = -1
            try verifie(pjsua_recorder_create(&f, 0, nil, -1, 0, &id), "Enregistrement")
            bandes[a] = id
            let b = pjsua_recorder_get_conf_port(id)
            pjsua_conf_connect(p, b); pjsua_conf_connect(0, b)
            joue("annonce", annonce, vers: [p, 0, b], boucle: false)
        }
    }
    public func cesseDEnregistrer(_ a: Int32) async { try? await sur { [self] in if let b = bandes.removeValue(forKey: a) { pjsua_recorder_destroy(b) }; arrete("annonce") } }

    /// Ce qui est déjà arrivé dans l’oreille, même avant que la personne décroche.
    public func paquetsRecus(_ a: Int32) async -> Int {
        (try? await sur { var s = pjsua_stream_stat(); return pjsua_call_get_stream_stat(a, 0, &s) == 0 ? Int(s.rtcp.rx.pkt) : 0 }) ?? 0
    }
    /// Où en est la voix, pour le rapport. Aucune adresse n’y figure.
    public func bilan(_ a: Int32) async -> String? {
        try? await sur {
            var s = pjsua_stream_stat(), i = pjmedia_transport_info(), ecouteur: UInt32 = 0, micro: UInt32 = 0
            guard pjsua_call_get_stream_stat(a, 0, &s) == 0 else { return "aucune voix ouverte" }
            pjmedia_transport_info_init(&i)
            var n = [CChar](repeating: 0, count: 80)
            if pjsua_call_get_med_transport_info(a, 0, &i) == 0 { _ = pj_sockaddr_print(&i.sock_info.rtp_addr_name, &n, Int32(n.count), 0) }
            let adresse = String(decoding: n.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            pjsua_conf_get_signal_level(0, &ecouteur, &micro)
            return "\(s.rtcp.rx.pkt) paquets reçus, \(s.rtcp.tx.pkt) envoyés, adresse annoncée \(adresse.isEmpty ? "inconnue" : Chemins.privee(adresse) ? "privée" : "publique"), son \(pjsua_snd_is_active() != 0 ? "ouvert" : "fermé"), micro \(micro), écouteur \(ecouteur)"
        }
    }
    public func qualite(_ a: Int32) async -> Qualite? {
        try? await sur {
            var s = pjsua_stream_stat()
            guard pjsua_call_get_stream_stat(a, 0, &s) == 0 else { throw ErreurSIP(texte: "") }
            let recus = Double(s.rtcp.rx.pkt), perdus = Double(s.rtcp.rx.loss)
            return Qualite(delai: Int(s.rtcp.rtt.mean) / 1000, perte: recus + perdus > 0 ? perdus / (recus + perdus) * 100 : 0)
        }
    }

    // MARK: Ce que PJSIP raconte

    fileprivate func ligne(_ n: pjsua_acc_id) -> UUID? { verrou.withLock { comptes.first { $0.value == n }?.key } }
    fileprivate func oublie(_ a: Int32) {
        verrou.withLock { _ = muets.remove(a) }
        fil.fais { [self] in if let b = bandes.removeValue(forKey: a) { pjsua_recorder_destroy(b) }; if pjsua_call_get_count() == 0 { verrou.withLock { reunis = false }; for n in Array(joueurs.keys) { arrete(n) } } }
    }
}

private func surInscription(_ n: pjsua_acc_id, _ i: UnsafeMutablePointer<pjsua_reg_info>?) {
    guard let m = Moteur.courant, let c = i?.pointee.cbparam?.pointee, let l = m.ligne(n) else { return }
    let bien = c.status == 0 && c.code / 100 == 2
    var code = Int(c.code), dit = c.reason.texte
    if c.status == 0, let r = c.rdata {
        // Le détail du refus, « 399 serveur "raison" ».
        let t = Textes()
        var nom = t("Warning")
        if let msg = r.pointee.msg_info.msg, let h = pjsip_msg_find_hdr_by_name(msg, &nom, nil) {
            let m = h.assumingMemoryBound(to: pjsip_generic_string_hdr.self).pointee.hvalue.texte.split(separator: "\"")
            if m.count > 1 { dit += ", \(m[1])" }
        }
        // Refusée sans qu’on lui ait demandé de prouver qui elle est.
        if code == 403, let x = pjsip_rdata_get_tsx(r), let q = x.pointee.last_tx, let msg = q.pointee.msg, pjsip_msg_find_hdr(msg, PJSIP_H_AUTHORIZATION, nil) == nil { code = Moteur.porteFermee }
    }
    m.dire(.inscrite(ligne: l, code: bien ? (i?.pointee.renew == 0 ? 0 : 200) : c.code / 100 == 2 ? 503 : code, raison: c.status != 0 ? raison(c.status) : dit))
}
private func surEntrant(_ n: pjsua_acc_id, _ a: pjsua_call_id, _ r: UnsafeMutablePointer<pjsip_rx_data>?) {
    guard let m = Moteur.courant, let l = m.ligne(n) else { pjsua_call_hangup(a, 480, nil, nil); return }
    var i = pjsua_call_info()
    guard pjsua_call_get_info(a, &i) == 0 else { return }
    var qui = AdresseSIP(i.remote_info.texte)
    // L’opérateur donne parfois le vrai numéro à part.
    if let msg = r?.pointee.msg_info.msg, !Numeros.estMasque(qui.utilisateur) {
        let t = Textes()
        var nom = t("P-Asserted-Identity")
        if let h = pjsip_msg_find_hdr_by_name(msg, &nom, nil) {
            let sur = AdresseSIP(h.assumingMemoryBound(to: pjsip_generic_string_hdr.self).pointee.hvalue.texte)
            if !sur.utilisateur.isEmpty { qui.utilisateur = sur.utilisateur; if qui.nom.isEmpty { qui.nom = sur.nom } }
        }
    }
    m.dire(.entrant(appel: a, ligne: l, numero: qui.utilisateur, nom: qui.nom))
}
private func surEtat(_ a: pjsua_call_id, _ e: UnsafeMutablePointer<pjsip_event>?) {
    var i = pjsua_call_info()
    guard let m = Moteur.courant, pjsua_call_get_info(a, &i) == 0 else { return }
    let etat: EtatSIP
    switch i.state {
    case PJSIP_INV_STATE_CALLING: etat = .cherche
    case PJSIP_INV_STATE_EARLY: guard i.role == PJSIP_ROLE_UAC else { return }; etat = .sonne
    case PJSIP_INV_STATE_CONFIRMED: etat = .parle
    case PJSIP_INV_STATE_DISCONNECTED: etat = .fini; m.oublie(a)
    default: return
    }
    m.dire(.etat(appel: a, etat, code: Int(i.last_status.rawValue), raison: i.last_status_text.texte))
}
private func surVoix(_ a: pjsua_call_id) {
    var i = pjsua_call_info()
    guard let m = Moteur.courant, pjsua_call_get_info(a, &i) == 0 else { return }
    m.branche(a)
    guard i.media_status == PJSUA_CALL_MEDIA_ACTIVE || i.media_status == PJSUA_CALL_MEDIA_REMOTE_HOLD else { return }
    let codec: Codec? = fixe({ _ in }) { (s: UnsafeMutablePointer<pjsua_stream_info>) in pjsua_call_get_stream_info(a, 0, s) == 0 ? Codec.nomme(s.pointee.info.aud.fmt.encoding_name.texte).map { $0 == .pcma || $0 == .pcmu ? (s.pointee.info.aud.fmt.pt == 0 ? .pcmu : .pcma) : $0 } : nil }
    var b = [CChar](repeating: 0, count: 6000)
    let detail = b.withUnsafeMutableBufferPointer { p -> String in pjsua_call_dump(a, 1, p.baseAddress, .init(p.count), " ") == 0 ? String(cString: p.baseAddress!) : "" }
    m.dire(.voix(appel: a, attenteDistante: i.media_status == PJSUA_CALL_MEDIA_REMOTE_HOLD, codec: codec, chiffree: detail.contains("SRTP status: Active")))
}
private func surTransfert(_ a: pjsua_call_id, _ code: Int32, _ t: UnsafePointer<pj_str_t>?, _ fini: pj_bool_t, _ encore: UnsafeMutablePointer<pj_bool_t>?) { Moteur.courant?.dire(.transfert(appel: a, code: Int(code), fini: fini != 0)) }
private func surMessages(_ n: pjsua_acc_id, _ i: UnsafeMutablePointer<pjsua_mwi_info>?) {
    guard let m = Moteur.courant, let l = m.ligne(n), let c = i?.pointee.rdata?.pointee.msg_info.msg?.pointee.body?.pointee, let d = c.data else { return }
    let t = String(decoding: UnsafeRawBufferPointer(start: d, count: Int(c.len)), as: UTF8.self)
    m.dire(.messages(ligne: l, nombre: Messagerie.nouveaux(t), compte: Messagerie.compte(t)))
}
