import Coeur
import Moteur
import Observation
import UIKit
import UserNotifications

enum EtatLigne: Equatable { case connexion, prete, refusee, barree, coupee, panne(Date) }

/// Une conversation, du premier son au dernier.
@Observable final class EnCours: Identifiable {
    enum Phase: Equatable { case prepare, cherche, sonne, entrant, parle, fini(Echec?) }
    let id = UUID()
    let numero: String, nom: String, ligne: UUID, sortant: Bool, debut = Date.now
    var phase: Phase
    var depuis: Date?
    var attente = false
    var attenteDistante = false
    var muet = false
    var chiffree = false
    var codec: Codec?
    var enregistre: String?
    var masque = false
    @ObservationIgnored var sip: Int32?
    /// Ce qui reste à essayer si l’opérateur ne reconnaît pas le numéro.
    @ObservationIgnored var formats: [FormatNumero] = []
    @ObservationIgnored var format = FormatNumero.automatique
    @ObservationIgnored var premierEchec: Int?
    @ObservationIgnored var parMoi = false
    /// L’opérateur envoie du son avant que la personne décroche : sa tonalité, ou une annonce.
    @ObservationIgnored var voixAvance = false
    @ObservationIgnored var bandes: [String] = []
    init(numero: String, nom: String, ligne: UUID, sortant: Bool) { self.numero = numero; self.nom = nom; self.ligne = ligne; self.sortant = sortant; phase = sortant ? .prepare : .entrant }
    var vivant: Bool { if case .fini = phase { false } else { true } }
    func duree(_ d: Date = .now) -> Int { depuis.map { max(0, Int(d.timeIntervalSince($0))) } ?? 0 }
}

enum Installation { case reussie(Ligne, delai: Int?), refusee, barree, muette }

/// Relie tout : les lignes, les appels, iOS et ce que l’appli retient.
@Observable final class Telephone {
    let donnees: Donnees, carnet: Carnet, reseau: Reseau, son = Son()
    private(set) var etats: [UUID: EtatLigne] = [:]
    private(set) var delais: [UUID: Int] = [:]
    /// Le délai de chaque serveur d’une ligne, rempli au fil des réponses.
    private(set) var serveurs: [UUID: [DelaiServeur]] = [:]
    /// Ceux de la ligne qu’on est en train d’ajouter.
    var essayes: [DelaiServeur] { enCours.flatMap { serveurs[$0] } ?? [] }
    private var enCours: UUID?
    private(set) var messages: [UUID: Int] = [:]
    /// Deux au plus : celui à qui l’on parle, et l’autre.
    private(set) var appels: [EnCours] = []
    private(set) var reunis = false
    /// L’écran d’appel, déplié ou réduit.
    var deplie = false
    var info: String?
    var microRefuse = false
    /// Vrai tant que l’écran de connexion n’a pas été refermé.
    var enInstallation = false
    private(set) var journal: [(date: Date, texte: String)] = []
    private(set) var qualite: Qualite?

    @ObservationIgnored private let systeme = Systeme()
    @ObservationIgnored private var moteur: Moteur!
    @ObservationIgnored private var attentes: [UUID: (essai: Int, suite: CheckedContinuation<Int, Never>)] = [:]
    @ObservationIgnored private var essais = 0
    @ObservationIgnored private var codes: [Int32: CheckedContinuation<Bool, Never>] = [:]
    @ObservationIgnored private var ignores: Set<Int32> = []
    @ObservationIgnored private var orphelins: [Int32: [Evenement]] = [:]
    @ObservationIgnored private var lancements = 0
    @ObservationIgnored private var connexions: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var auFond: UIBackgroundTaskIdentifier = .invalid
    @ObservationIgnored private var sortie: Task<Void, Never>?
    @ObservationIgnored private var endormi = false
    @ObservationIgnored private let demo: Bool

    init(donnees: Donnees, carnet: Carnet, reseau: Reseau, demo: Bool = false) {
        self.donnees = donnees; self.carnet = carnet; self.reseau = reseau; self.demo = demo
        let (flux, plume) = AsyncStream.makeStream(of: Evenement.self)
        moteur = Moteur { plume.yield($0) }
        systeme.fais = { [weak self] in self?.suis($0) ?? false }
        systeme.parole = { [weak self] in self?.moteur.micro($0) }
        systeme.toutCoupe = { [weak self] in guard let self else { return }; for a in appels where a.vivant { a.parMoi = true; if let s = a.sip { moteur.raccroche(s) } } }
        Task { [weak self] in for await e in flux { self?.recois(e) } }
        guard !demo else { return }
        systeme.ouvre(dansTelephone: donnees.prefs.dansTelephone)
    }
    func demarre() async {
        guard !demo else { return }
        note("Appli ouverte")
        do { try await moteur.demarre(agent: "Alovo/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1")") } catch { note("Le moteur ne démarre pas"); return }
        for l in donnees.lignes { connecte(l.id) }
    }
    func note(_ t: String) { journal.insert((.now, t), at: 0); if journal.count > 80 { journal.removeLast() } }

    // MARK: Lignes

    func etat(_ id: UUID) -> EtatLigne { etats[id] ?? .connexion }
    var enPanne: [Ligne] { donnees.lignes.filter { switch etat($0.id) { case .panne, .refusee, .barree: true; default: false } } }

    /// `sonde` vaut vrai quand le chemin connu n’est peut-être plus le bon.
    func connecte(_ id: UUID, sonde: Bool = false) {
        guard !demo else { return }
        connexions[id]?.cancel()
        etats[id] = .connexion
        connexions[id] = Task { await rejoins(id, sonde: sonde) }
    }
    private func rejoins(_ id: UUID, sonde: Bool) async {
        guard let l = donnees.ligne(id) else { return }
        let mdp = Coffre.lis(id.uuidString), cle = Coffre.lis(id.uuidString + ".passage")
        if let c = l.chemin, !sonde {
            let code = await essaie(l, c, mdp, cle)
            if Task.isCancelled || code == 200 || Self.codesFaux(code) { return }
        }
        guard reseau.ouvert else { etats[id] = .panne(.now); return }
        var barrees: Set<Bool> = [], n = 0, file = await chemins(l)
        while n < 4, !Task.isCancelled, !file.isEmpty {
            let (c, d) = file.removeFirst()
            if barrees.contains(c.v6) { continue }
            n += 1
            let code = await essaie(l, c, mdp, cle)
            if Task.isCancelled { return }
            if code == 200 { donnees.change(id) { $0.chemin = c }; if let d { delais[id] = Int(d.rounded()) }; return }
            if Self.codesFaux(code) { return }
            if code == Moteur.porteFermee { barrees.insert(c.v6); Self.tenteV6(c, l, &file) }
        }
        if Task.isCancelled { return }
        if !barrees.isEmpty { etats[id] = .barree } else { if etat(id) != .refusee { etats[id] = .panne(.now) }; note("\(l.nom), pas de réponse du serveur") }
    }
    /// Refusée en IPv4 : l’IPv6 peut passer, même si la sonde n’a rien trouvé par là.
    private static func tenteV6(_ c: Chemin, _ l: Ligne, _ file: inout [(Chemin, Double?)]) {
        guard !c.v6, l.reglages.adresses == .automatique, c.hote.contains(where: \.isLetter), !file.contains(where: \.0.v6) else { return }
        file.append((Chemin(hote: c.hote, port: c.port, transport: c.transport, v6: true), nil))
    }
    private static func codesFaux(_ c: Int) -> Bool { [401, 403, 404, 407].contains(c) }

    /// Les chemins qui répondent. Certains serveurs ignorent la question : on tente alors l’inscription à l’aveugle.
    private func chemins(_ l: Ligne, sursis: Double = 0.7) async -> [(Chemin, Double?)] {
        var e = Chemins.entrees(serveurs: l.serveurs, domaine: l.domaine, transport: l.reglages.transport)
        if l.serveurs.isEmpty { e = await Sonde.annonces(l.domaine).filter { l.reglages.transport == nil || $0.transport == l.reglages.transport } + e }
        let entrees = e, id = l.id
        serveurs[id] = Chemins.serveurs(entrees)
        let r = await Sonde.mesure(entrees, adresses: l.reglages.adresses, prive: l.reglages.certificatPrive, identite: AdresseSIP.echappe(l.utilisateur) + "@" + l.domaine, sursis: sursis) { [weak self] c, d in Task { @MainActor in self?.repond(id, entrees, c, d) } }
        for x in r { repond(id, entrees, x.chemin, x.delai) }
        serveurs[id] = serveurs[id]?.map { var s = $0; s.muet = s.delai == nil; return s }
        guard r.isEmpty else { return r.map { ($0.chemin, $0.delai) } }
        return e.sorted { ($0.transport == .udp ? 0 : 1) < ($1.transport == .udp ? 0 : 1) }.prefix(2).flatMap { x in [false, true].filter { l.reglages.adresses == .automatique || (l.reglages.adresses == .v6) == $0 }.map { (Chemin(hote: x.hote, port: x.port, transport: x.transport, v6: $0), nil) } }
    }
    private func repond(_ id: UUID, _ e: [Entree], _ c: Chemin, _ d: Double) {
        let nom = Chemins.nom(c.hote, c.port, parmi: e)
        if let i = serveurs[id]?.firstIndex(where: { $0.nom == nom }) { serveurs[id]?[i].note(d) }
    }
    /// Une ligne déjà connectée ne sonde plus ses serveurs : sa page le demande.
    func mesureServeurs(_ id: UUID) async {
        guard !demo, serveurs[id] == nil, let l = donnees.ligne(id), l.serveurs.count > 1 else { return }
        _ = await chemins(l, sursis: Self.patience)
    }
    /// Assez long pour que les serveurs lents, ou ceux qui ignorent la première question, aient aussi leur délai.
    private static let patience = 1.5
    /// Le code de l’opérateur, ou 408 s’il se tait.
    private func essaie(_ l: Ligne, _ c: Chemin, _ mdp: String, _ cle: String) async -> Int {
        let id = l.id
        reponds(id, 0)
        essais += 1
        let essai = essais
        return await withCheckedContinuation { k in
            attentes[id] = (essai, k)
            Task {
                do { try await moteur.demarre(agent: "Alovo"); try await moteur.inscris(Compte(ligne: l, chemin: c, motDePasse: mdp, clePassage: cle)) } catch { reponds(id, 503, essai); return }
                try? await Task.sleep(for: .seconds(8))
                reponds(id, 408, essai)
            }
        }
    }
    /// Un essai plus récent a pu prendre la place : on ne répond qu’au sien.
    private func reponds(_ id: UUID, _ code: Int, _ essai: Int? = nil) {
        guard let a = attentes[id], essai == nil || a.essai == essai else { return }
        attentes[id] = nil; a.suite.resume(returning: code)
    }

    /// Règle une nouvelle ligne toute seule : elle essaie chaque façon de se présenter, sur chaque chemin qui répond.
    func installe(_ codes: Codes, nom: String, icone: Icone, reglages: Reglages = Reglages()) async -> Installation {
        guard let premiere = codes.identites.first else { return .refusee }
        var base = codes.ligne(premiere, nom: nom, icone: icone)
        let transport = base.reglages.transport
        base.reglages = reglages; if base.reglages.transport == nil { base.reglages.transport = transport }
        var refusee = false, barrees: Set<Bool> = [], n = 0
        if let enCours { serveurs[enCours] = nil }
        enCours = base.id; refus = []
        var file = await chemins(base, sursis: codes.serveurs.count > 1 ? Self.patience : 0.7)
        while n < 4, !file.isEmpty {
            let (c, d) = file.removeFirst()
            if barrees.contains(c.v6) { continue }
            n += 1
            var fermee = false
            for i in codes.identites {
                if Task.isCancelled { return .muette }
                var l = codes.ligne(i, nom: nom, icone: icone)
                l.reglages = base.reglages; l.chemin = c
                let code = await essaie(l, c, codes.motDePasse, "")
                if code == 200 {
                    guard Coffre.garde(l.id.uuidString, codes.motDePasse) else { moteur.retire(l.id); return .muette }
                    donnees.lignes.append(l)
                    if donnees.lignes.count == 1 { donnees.choisis(l.id) }
                    if let d { delais[l.id] = Int(d.rounded()) }
                    serveurs[l.id] = serveurs[base.id]
                    etats[l.id] = .prete
                    note("\(nom), connectée en \(c.transport.rawValue)")
                    return .reussie(l, delai: d.map { Int($0.rounded()) })
                }
                moteur.retire(l.id); etats[l.id] = nil
                let dit = "\(c.v6 ? "IPv6" : "IPv4"), \(c.transport.rawValue) : " + (code == 408 ? "pas de réponse" : "\(code == Moteur.porteFermee ? 403 : code) \(raisons[l.id] ?? "")"); raisons[l.id] = nil
                if !refus.contains(dit) { refus.append(dit); note("Installation, \(dit)") }
                // Un autre nom peut plaire davantage : on les essaie tous avant de conclure.
                if code == Moteur.porteFermee { fermee = true } else if Self.codesFaux(code) { refusee = true } else { break }
            }
            if fermee { barrees.insert(c.v6); Self.tenteV6(c, base, &file) }
            // Refusée partout ici : un autre chemin mène aux mêmes codes.
            if refusee { return .refusee }
        }
        return barrees.isEmpty ? .muette : .barree
    }
    /// Ce que l’opérateur a répondu pendant la dernière installation manquée.
    private(set) var refus: [String] = []
    @ObservationIgnored private var raisons: [UUID: String] = [:]
    func presente() { enInstallation = false }
    /// Un réglage a changé : la ligne se présente de nouveau.
    func reapplique(_ id: UUID) { moteur.retire(id); connecte(id, sonde: true) }
    func supprime(_ id: UUID) { connexions[id]?.cancel(); moteur.retire(id); etats[id] = nil; messages[id] = nil; serveurs[id] = nil; donnees.supprime(id) }
    func teste(_ id: UUID) async -> Int? {
        guard let l = donnees.ligne(id) else { return nil }
        if demo { return 22 }
        let r = await chemins(l, sursis: Self.patience).compactMap(\.1).min().map { Int($0.rounded()) }
        if let r { delais[id] = r }
        if etat(id) != .prete { connecte(id, sonde: true); await connexions[id]?.value }
        return r
    }
    /// Un autre réseau : les anciennes adresses ne valent plus rien.
    func reseauChange() {
        guard !demo, !endormi else { return }
        if !reseau.ouvert { for l in donnees.lignes { etats[l.id] = .panne(.now) }; note("Pas d’internet"); return }
        note("Réseau : \(reseau.nom)")
        if appels.contains(where: \.vivant) { Task { await moteur.reseauChange() } } else { for l in donnees.lignes { connecte(l.id, sonde: true) } }
    }

    // MARK: Devant et derrière

    /// iOS endort l’appli peu après qu’on la quitte. La ligne sonne encore vingt secondes, puis dit à l’opérateur qu’elle s’absente.
    func passeDerriere() {
        donnees.ecrisMaintenant()
        guard !demo, auFond == .invalid else { return }
        auFond = UIApplication.shared.beginBackgroundTask { [weak self] in self?.sEndort() }
        sortie = Task {
            try? await Task.sleep(for: .seconds(20))
            while !Task.isCancelled, appels.contains(where: \.vivant) { try? await Task.sleep(for: .seconds(1)) }
            guard !Task.isCancelled else { return }
            endormi = true
            for l in donnees.lignes { moteur.suspends(l.id) }
            try? await Task.sleep(for: .seconds(1.5))
            sEndort()
        }
    }
    private func sEndort() { if auFond != .invalid { UIApplication.shared.endBackgroundTask(auFond); auFond = .invalid } }
    func passeDevant() {
        sortie?.cancel(); sEndort()
        guard endormi else { return }
        endormi = false
        for l in donnees.lignes { connecte(l.id, sonde: true) }
    }

    // MARK: Appeler

    func urgence(_ n: String) -> Bool { Pays.avec(donnees.pays).urgences.contains(Numeros.net(n)) }
    func parLeForfait(_ n: String) { if let u = URL(string: "tel:" + AdresseSIP.echappe(Numeros.net(n))) { UIApplication.shared.open(u) } }
    /// La ligne prévue pour cette personne, sinon celle qui est cochée.
    func lignePour(_ n: String) -> Ligne? { donnees.ligne(donnees.depuis[donnees.cle(n)]) ?? donnees.defaut }

    func appelle(_ numero: String, nom: String? = nil, ligne: UUID? = nil, masque: Bool = false) {
        let n = Numeros.estUnNom(numero) ? numero.trimmingCharacters(in: .whitespaces) : Numeros.net(numero)
        guard !n.isEmpty else { return }
        // Les secours doivent savoir où l’on est : toujours par le réseau mobile.
        if urgence(n) { parLeForfait(n); return }
        guard let l = donnees.ligne(ligne) ?? lignePour(n) else { return }
        guard appels.filter(\.vivant).count < 2 else { info = "Deux appels à la fois, pas plus."; return }
        appels.removeAll { !$0.vivant }
        let a = EnCours(numero: n, nom: nom ?? carnet.nom(n, pays: l.reglages.pays), ligne: l.id, sortant: true)
        a.masque = masque || donnees.prefs.masque
        a.format = l.format
        if l.format == .automatique { a.formats = Numeros.autresFormats(n, pays: l.reglages.pays) }
        appels.append(a); deplie = true; reunis = false
        if demo { return }
        guard reseau.ouvert else { termine(a, .reseau); return }
        Task {
            guard Son.microOuvert ? true : await Son.demandeLeMicro() else { microRefuse = true; oublie(a); return }
            for autre in appels where autre !== a && autre.vivant && !autre.attente { systeme.demande(.attente(autre.id, true)) }
            son.prepare()
            if await systeme.demarre(a.id, n, a.nom) {
                // iOS a dit oui, mais ne rappelle pas toujours.
                try? await Task.sleep(for: .seconds(2))
                if a.phase == .prepare, !a.parMoi { _ = suis(.demarre(a.id)) }
            } else { prendsLaParole(); _ = suis(.demarre(a.id)) }
        }
    }
    private func prendsLaParole() { son.prepare(); if son.active(true) { moteur.micro(true) } }
    private func oublie(_ a: EnCours) { appels.removeAll { $0 === a }; if appels.isEmpty { deplie = false } }

    private func codecs(_ l: Ligne) -> [Codec] {
        let r = l.reglages.codecs, propres = r == Codec.habituels && !donnees.prefs.hd ? r.filter { !$0.hd } : r
        // En économie, Opus d’abord : c’est lui qui consomme le moins.
        return l.reglages.economiser && reseau.mobile ? [.opus] + propres.filter { $0 != .opus } : propres
    }
    private func lance(_ a: EnCours) {
        guard let l = donnees.ligne(a.ligne) else { return }
        a.phase = .cherche; a.voixAvance = false
        let n = Numeros.compose(a.numero, format: a.format, pays: l.reglages.pays, sortie: l.reglages.sortie)
        lancements += 1
        Task {
            do {
                let s = try await moteur.appelle(l.id, n, codecs: codecs(l), masque: a.masque)
                lancements -= 1
                a.sip = s; systeme.seConnecte(a.id)
                let retard = orphelins.removeValue(forKey: s) ?? []
                if lancements == 0 { orphelins = [:] }
                if a.parMoi { moteur.raccroche(s) }
                for e in retard { recois(e) }
            } catch {
                lancements -= 1
                note("\(l.nom), appel impossible"); systeme.fini(a.id, .failed); termine(a, reseau.ouvert ? .panne : .reseau)
            }
        }
    }

    /// Un code de l’opérateur, « *21*…# » : il décroche, enregistre et raccroche. Rien ne s’affiche.
    func envoieCode(_ t: String, ligne: UUID) async -> Bool {
        guard let l = donnees.ligne(ligne) else { return false }
        if demo { return true }
        lancements += 1
        guard let s = try? await moteur.appelle(l.id, t, codecs: codecs(l), masque: false) else { lancements -= 1; return false }
        lancements -= 1
        let retard = orphelins.removeValue(forKey: s) ?? []
        return await withCheckedContinuation { k in
            codes[s] = k
            for e in retard { recois(e) }
            Task { try? await Task.sleep(for: .seconds(12)); if let k = codes.removeValue(forKey: s) { ignores.insert(s); moteur.raccroche(s); k.resume(returning: false) } }
        }
    }

    // MARK: En appel

    var actuel: EnCours? { appels.first { $0.vivant && !$0.attente } ?? appels.first(where: \.vivant) ?? appels.first }
    var autre: EnCours? { let x = actuel; return appels.first { $0.vivant && $0 !== x } }

    func repond(_ a: EnCours) {
        for b in appels where b !== a && b.vivant && !b.attente { systeme.demande(.attente(b.id, true)) }
        systeme.demande(.repond(a.id))
    }
    func raccroche(_ a: EnCours) { a.parMoi = true; if demo { termine(a, nil); return }; systeme.demande(.termine(a.id)) }
    func coupe(_ a: EnCours) { if demo { a.muet.toggle(); return }; systeme.demande(.muet(a.id, !a.muet)) }
    func attends(_ a: EnCours) { if demo { a.attente.toggle(); return }; systeme.demande(.attente(a.id, !a.attente)) }
    func touche(_ a: EnCours, _ c: Character) { Son.touche(c); if !demo { systeme.demande(.touches(a.id, String(c))) } }
    func permute() {
        guard let a = actuel, let b = autre else { return }
        if demo { a.attente = true; b.attente = false; return }
        systeme.demande(.attente(a.id, true)); systeme.demande(.attente(b.id, false))
    }
    func reunit() {
        let l = appels.filter { $0.vivant && $0.depuis != nil }
        guard l.count == 2 else { return }
        reunis = true
        Task {
            // Pas par iOS : il remettrait aussitôt l’un des deux en attente.
            for a in l where a.attente { if let s = a.sip { try? await moteur.attente(s, false); a.attente = false } }
            moteur.reunis(l.compactMap(\.sip), true)
        }
    }
    func transfere(_ a: EnCours, vers numero: String) {
        guard let l = donnees.ligne(a.ligne) else { return }
        info = "Transfert en cours…"
        guard let s = a.sip else { return }
        Task { do { try await moteur.transfere(s, vers: Numeros.compose(numero, format: l.format, pays: l.reglages.pays, sortie: l.reglages.sortie)) } catch { info = "Transfert refusé par l’opérateur." } }
    }
    /// Les deux personnes se parlent, et je me retire.
    func relie() {
        guard let a = autre, let b = actuel, let x = a.sip, let y = b.sip else { return }
        info = "Transfert en cours…"
        Task { do { try await moteur.relie(x, y) } catch { info = "Transfert refusé par l’opérateur." } }
    }

    func enregistre(_ a: EnCours) async {
        guard let s = a.sip else { return }
        if a.enregistre != nil { await finisLaBande(a); return }
        guard let annonce = await Son.phrase("Cet appel est enregistré.") else { info = "Annonce impossible : l’appel n’est pas enregistré."; return }
        let nom = UUID().uuidString
        do { try await moteur.enregistre(s, dans: Donnees.enregistrements.appendingPathComponent(nom + ".wav"), annonce: annonce); a.enregistre = nom } catch { info = "Enregistrement impossible." }
    }
    private func finisLaBande(_ a: EnCours) async {
        guard let nom = a.enregistre else { return }
        a.enregistre = nil
        if let s = a.sip { await moteur.cesseDEnregistrer(s) }
        let brut = Donnees.enregistrements.appendingPathComponent(nom + ".wav"), petit = Donnees.enregistrements.appendingPathComponent(nom + ".m4a")
        let bien = await Task.detached { Son.compresse(brut, petit) }.value
        if bien { try? FileManager.default.removeItem(at: brut) }
        a.bandes.append(nom + (bien ? ".m4a" : ".wav"))
    }
    func releveQualite() async { if let s = actuel?.sip, !demo { qualite = await moteur.qualite(s) } }

    /// Ce qu’iOS, ou l’appli, demande vraiment de faire.
    private func suis(_ d: Systeme.Demande) -> Bool {
        func trouve(_ id: UUID) -> EnCours? { appels.first { $0.id == id && $0.vivant } }
        switch d {
        case let .demarre(id):
            guard let a = trouve(id) else { return false }
            if a.phase == .prepare { son.prepare(); lance(a) }
        case let .repond(id):
            guard let a = trouve(id), let s = a.sip else { return false }
            son.sonne(false); son.prepare()
            if !systeme.connait(id) { prendsLaParole() }
            deplie = true
            Task { do { try await moteur.decroche(s) } catch { note("Réponse impossible") } }
        case let .termine(id):
            guard let a = trouve(id) else { return false }
            a.parMoi = true
            if let s = a.sip { moteur.raccroche(s, code: a.phase == .entrant ? 603 : 0) } else if a.phase == .prepare { termine(a, nil) }
        case let .muet(id, oui):
            guard let a = trouve(id), let s = a.sip else { return false }
            a.muet = oui; moteur.coupe(s, oui)
        case let .attente(id, oui):
            guard let a = trouve(id), let s = a.sip, a.depuis != nil else { return false }
            if a.attente == oui || reunis { return true }
            a.attente = oui
            Task { do { try await moteur.attente(s, oui) } catch { a.attente = !oui } }
        case let .touches(id, t):
            guard let a = trouve(id), let s = a.sip else { return false }
            let mode = donnees.ligne(a.ligne)?.reglages.touches ?? .automatique
            for c in t { moteur.touche(s, c, par: mode) }
        }
        return true
    }

    // MARK: Ce qui arrive

    private func recois(_ e: Evenement) {
        switch e {
        case let .inscrite(id, code, raison): if code != 200 { raisons[id] = raison }; inscrite(id, code)
        case let .entrant(s, l, n, nom): entrant(s, l, n, nom)
        case let .etat(s, x, code, dit):
            if ignores.contains(s) { if x == .fini { ignores.remove(s) }; return }
            if codes[s] != nil { if x == .parle || x == .fini { codes.removeValue(forKey: s)?.resume(returning: x == .parle); if x == .parle { ignores.insert(s); Task { try? await Task.sleep(for: .seconds(2)); moteur.raccroche(s) } } }; return }
            guard let a = appels.first(where: { $0.sip == s && $0.vivant }) else { if lancements > 0 { orphelins[s, default: []].append(e) }; return }
            if a.sortant, code > 0, x == .sonne || (x == .fini && a.depuis == nil) { note("Appel, l’opérateur répond : \(code) \(dit)") }
            etat(a, x, code)
        case let .voix(s, distante, codec, chiffree):
            guard let a = appels.first(where: { $0.sip == s && $0.vivant }) else { if lancements > 0 { orphelins[s, default: []].append(e) }; return }
            a.attenteDistante = distante; a.codec = codec ?? a.codec; a.chiffree = chiffree
            if a.sortant, a.depuis == nil, !a.voixAvance { a.voixAvance = true; moteur.tonalite(nil); if a.phase == .sonne { accompagne(a) } }
        case let .transfert(s, code, fini):
            guard fini, let a = appels.first(where: { $0.sip == s && $0.vivant }) else { return }
            if code / 100 == 2 { info = "Appel transféré."; for x in appels where x.vivant && (x === a || x === autre) { raccroche(x) } } else { info = "Transfert refusé : \(Echec(code: code).titre.lowercased())." }
        case let .messages(id, n, compte):
            messages[id] = n
            if !compte.isEmpty, donnees.ligne(id)?.messagerie.isEmpty == true { donnees.change(id) { $0.messagerie = compte } }
        }
    }
    private func inscrite(_ id: UUID, _ code: Int) {
        guard code != 0 else { if donnees.ligne(id) != nil, attentes[id] == nil { etats[id] = .coupee }; return }
        let avant = etats[id], nom = donnees.ligne(id)?.nom
        reponds(id, code)
        guard let nom else { return }
        if code == 200 { etats[id] = .prete; if avant != .prete { note("\(nom), connectée en \(donnees.ligne(id)?.chemin?.transport.rawValue ?? "SIP")") } } else if Self.codesFaux(code) { etats[id] = .refusee; note("\(nom), codes refusés") } else if code == Moteur.porteFermee { etats[id] = .barree; note("\(nom), connexion refusée : \(raisons[id] ?? "")") } else if connexions[id] == nil || avant == .prete { etats[id] = .panne(.now); note("\(nom), pas de réponse du serveur") }
    }
    private func entrant(_ s: Int32, _ id: UUID, _ n: String, _ nomReseau: String) {
        guard let l = donnees.ligne(id) else { moteur.raccroche(s, code: 480); return }
        let p = donnees.prefs, masque = Numeros.estMasque(n), connu = carnet.qui(n) != nil
        func refuse(_ code: Int, _ sens: Sens) { ignores.insert(s); moteur.raccroche(s, code: code); donnees.note(Appel(numero: n, nom: nomReseau, sens: sens, date: .now, ligne: id, vu: sens != .manque)) }
        if (!masque && donnees.estBloque(n)) || (p.anonymes && masque) || (p.demarchage && !connu && Numeros.estDuDemarchage(n)) { return refuse(603, .refuse) }
        if !l.sonne || l.horaires?.ouvert(.now) == false { return refuse(480, .manque) }
        let vivants = appels.filter(\.vivant)
        if vivants.count >= 2 || (!vivants.isEmpty && !l.deuxieme) { return refuse(486, .manque) }
        appels.removeAll { !$0.vivant }
        let a = EnCours(numero: n, nom: carnet.nom(n, sinon: nomReseau, pays: l.reglages.pays), ligne: id, sortant: false)
        a.sip = s; appels.append(a); moteur.sonne(s, codecs: codecs(l))
        Task {
            if !Son.microOuvert { _ = await Son.demandeLeMicro() }
            guard a.vivant else { return }
            if await systeme.sonne(a.id, n, a.nom) { if !a.vivant { systeme.fini(a.id, .remoteEnded) } } else if a.phase == .entrant { deplie = true; if vivants.isEmpty { son.sonne(true) } else { moteur.tonalite(Sons.bip) } }
        }
    }
    private func etat(_ a: EnCours, _ x: EtatSIP, _ code: Int) {
        switch x {
        case .cherche: break
        case .sonne:
            // Seul 180 dit que le téléphone d’en face sonne. Avant, l’opérateur cherche encore, ou parle : surtout ne pas couvrir son annonce.
            if a.depuis == nil, a.phase != .sonne, code == 180 { a.phase = .sonne; apprends(a); accompagne(a) }
        case .parle:
            guard a.depuis == nil else { return }
            moteur.tonalite(nil); a.depuis = .now; a.phase = .parle; apprends(a)
            if a.sortant { systeme.parle(a.id) }
            Task { for s in [3, 12] { try? await Task.sleep(for: .seconds(s)); guard a.vivant, let n = a.sip, let b = await moteur.bilan(n) else { return }; note("Voix : \(b)") } }
        case .fini:
            moteur.tonalite(nil); son.sonne(false)
            // L’opérateur ne lit pas le numéro sous cette forme : on l’écrit autrement avant de renoncer.
            if a.sortant, a.phase == .cherche, !a.parMoi, [404, 484, 604].contains(code), !a.formats.isEmpty { a.premierEchec = a.premierEchec ?? code; a.format = a.formats.removeFirst(); a.sip = nil; lance(a); return }
            let rate = a.sortant && a.depuis == nil && !a.parMoi && code >= 300
            systeme.fini(a.id, a.depuis != nil ? .remoteEnded : rate ? .failed : a.sortant ? .remoteEnded : .unanswered)
            termine(a, rate ? Echec(code: a.premierEchec ?? code) : nil)
        }
    }
    /// Ça sonne en face. L’appli joue la tonalité, sauf tant que l’opérateur envoie la sienne.
    private func accompagne(_ a: EnCours) {
        guard a.voixAvance, let s = a.sip else { moteur.tonalite(Sons.retour); return }
        Task {
            var avant = await moteur.paquetsRecus(s), joue = false
            while a.phase == .sonne {
                try? await Task.sleep(for: .seconds(1))
                let n = await moteur.paquetsRecus(s), muet = n == avant
                avant = n
                guard a.phase == .sonne else { return }
                if muet != joue { joue = muet; moteur.tonalite(muet ? Sons.retour : nil) }
            }
        }
    }
    private func apprends(_ a: EnCours) { if a.premierEchec != nil { let f = a.format; donnees.change(a.ligne) { $0.formatAppris = f } } }

    private func termine(_ a: EnCours, _ echec: Echec?) {
        guard a.vivant else { return }
        let duree = a.duree(), decroche = a.depuis != nil, etaitEntrant = a.phase == .entrant
        a.phase = .fini(echec)
        reunis = false
        let fiche = Appel(numero: a.numero, nom: a.nom, sens: a.sortant ? .sortant : decroche ? .entrant : a.parMoi && etaitEntrant ? .refuse : .manque, date: a.debut, duree: duree, ligne: a.ligne, echec: echec, vu: decroche || a.sortant || a.parMoi)
        donnees.note(fiche)
        Task {
            await finisLaBande(a)
            if let b = a.bandes.last, let i = donnees.appels.firstIndex(where: { $0.id == fiche.id }) { donnees.appels[i].enregistrement = b }
        }
        if let reste = appels.first(where: \.vivant) {
            appels.removeAll { $0 === a }
            if reste.attente { attends(reste) }
        } else {
            if !demo, !systeme.connait(a.id) { moteur.micro(false); _ = son.active(false) }
            // Un échec reste affiché, avec quoi faire ; sinon l’écran se ferme.
            if echec == nil { appels = []; deplie = false; info = nil } else { deplie = true }
        }
    }
    func ferme() { appels.removeAll { !$0.vivant }; if appels.isEmpty { deplie = false } }

    // MARK: Rappels

    func rappelle(_ numero: String, nom: String, quand: Date?) async -> Bool {
        let c = UNUserNotificationCenter.current(), k = donnees.cle(numero)
        c.removePendingNotificationRequests(withIdentifiers: [k])
        guard let quand else { donnees.rappels[k] = nil; return true }
        if !demo {
            guard (try? await c.requestAuthorization(options: [.alert, .sound])) == true else { return false }
            let m = UNMutableNotificationContent()
            m.title = "Rappeler \(nom)"; m.body = donnees.notes.first { $0.cle == k }?.texte ?? Numeros.joli(numero, pays: donnees.pays); m.sound = .default; m.userInfo = ["numero": numero]
            let d = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: quand)
            guard (try? await c.add(UNNotificationRequest(identifier: k, content: m, trigger: UNCalendarNotificationTrigger(dateMatching: d, repeats: false)))) != nil else { return false }
        }
        donnees.rappels[k] = quand
        return true
    }

    // MARK: Démonstration

    /// Des écrans remplis de personnes inventées, pour les photographier.
    func montre(_ l: [EnCours], etats e: [UUID: EtatLigne], messages m: [UUID: Int], delais d: [UUID: Int], serveurs s: [UUID: [DelaiServeur]]) { serveurs = s; appels = l; etats = e; messages = m; delais = d; deplie = !l.isEmpty; journal = [(.now, "Maison, connectée en UDP"), (.now, "Bureau, connectée en TLS"), (.now, "Appli ouverte")] }
}
