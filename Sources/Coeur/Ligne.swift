import Foundation

public enum Transport: String, Codable, CaseIterable, Sendable, Identifiable {
    case tls = "TLS", udp = "UDP", tcp = "TCP"
    public var id: String { rawValue }
    public var port: Int { self == .tls ? 5061 : 5060 }
}
public enum Chiffrement: String, Codable, CaseIterable, Sendable { case siPossible, toujours, jamais }
public enum Touches: String, Codable, CaseIterable, Sendable { case automatique, rtp, info, son }
public enum Adresses: String, Codable, CaseIterable, Sendable { case automatique, v4, v6 }
public enum Passage: String, Codable, CaseIterable, Sendable { case automatique, stun, turn, rien }

public enum Codec: String, Codable, CaseIterable, Sendable, Identifiable {
    case opus = "Opus", g722 = "G.722", pcma = "G.711 A", pcmu = "G.711 µ", gsm = "GSM", ilbc = "iLBC", speex = "Speex"
    public var id: String { rawValue }
    /// Les noms sous lesquels PJSIP les connaît.
    public var pjsip: [String] {
        switch self {
        case .opus: ["opus/48000"]
        case .g722: ["G722/16000"]
        case .pcma: ["PCMA/8000"]
        case .pcmu: ["PCMU/8000"]
        case .gsm: ["GSM/8000"]
        case .ilbc: ["iLBC/8000"]
        case .speex: ["speex/16000", "speex/8000"]
        }
    }
    public var hd: Bool { self == .opus || self == .g722 }
    public static let habituels: [Codec] = [.opus, .g722, .pcma, .pcmu]
    public static func nomme(_ encodage: String) -> Codec? {
        let e = encodage.lowercased()
        return allCases.first { c in c.pjsip.contains { $0.lowercased().hasPrefix(e + "/") } }
    }
}

/// Ce qu’un opérateur peut demander de changer. Tout est automatique au départ.
public struct Reglages: Codable, Hashable, Sendable {
    public var pays = "33"
    public var format = FormatNumero.automatique
    public var sortie = ""
    public var codecs = Codec.habituels
    public var economiser = false
    public var chiffrement = Chiffrement.siPossible
    public var touches = Touches.automatique
    public var transport: Transport?
    public var certificatPrive = false
    public var adresses = Adresses.automatique
    /// En secondes ; zéro laisse l’appli choisir.
    public var duree = 0
    /// En secondes ; zéro laisse l’appli choisir, moins un n’envoie rien.
    public var contact = 0
    public var passage = Passage.automatique
    public var serveurPassage = ""
    public var comptePassage = ""
    public var nomAffiche = ""
    public var numeroPresente = ""
    public init() {}

    public var changes: Int {
        let d = Reglages()
        return [pays != d.pays, format != d.format, sortie != d.sortie, codecs != d.codecs, economiser, chiffrement != d.chiffrement, touches != d.touches, transport != nil, certificatPrive, adresses != d.adresses, duree != 0, contact != 0, passage != d.passage, !nomAffiche.isEmpty, !numeroPresente.isEmpty].filter { $0 }.count
    }
}

/// Le chemin qui a marché la dernière fois.
public struct Chemin: Codable, Hashable, Sendable {
    public var hote: String
    public var port: Int
    public var transport: Transport
    public var v6: Bool
    /// Un serveur en IPv4 joint depuis un réseau mobile qui ne connaît que l’IPv6.
    public var traduit: Bool
    public init(hote: String, port: Int, transport: Transport, v6: Bool, traduit: Bool = false) { self.hote = hote; self.port = port; self.transport = transport; self.v6 = v6; self.traduit = traduit }
}

public struct Horaires: Codable, Hashable, Sendable {
    /// 1 pour dimanche, comme le calendrier d’Apple.
    public var jours: Set<Int> = [2, 3, 4, 5, 6]
    /// En minutes depuis minuit.
    public var debut = 9 * 60
    public var fin = 18 * 60
    public init() {}

    public func ouvert(_ d: Date, _ c: Calendar = .current) -> Bool {
        let x = c.dateComponents([.weekday, .hour, .minute], from: d), m = (x.hour ?? 0) * 60 + (x.minute ?? 0), jour = x.weekday ?? 1
        if debut <= fin { return jours.contains(jour) && m >= debut && m < fin }
        // De 20 h à 6 h : le matin appartient au jour d’avant.
        return m >= debut ? jours.contains(jour) : m < fin && jours.contains(jour == 1 ? 7 : jour - 1)
    }
    public var texte: String {
        let noms = ["", "dim.", "lun.", "mar.", "mer.", "jeu.", "ven.", "sam."], ordre = [2, 3, 4, 5, 6, 7, 1]
        let j = jours == [2, 3, 4, 5, 6] ? "Lundi au vendredi" : jours.count == 7 ? "Tous les jours" : ordre.filter(jours.contains).map { noms[$0] }.joined(separator: " ")
        return (j.isEmpty ? "Jamais" : j) + ", \(Self.heure(debut)) à \(Self.heure(fin))"
    }
    static func heure(_ m: Int) -> String { "\(m / 60) h" + (m % 60 == 0 ? "" : String(format: " %02d", m % 60)) }
}

public enum Icone: String, Codable, CaseIterable, Sendable { case maison = "house", bureau = "briefcase", atelier = "wrench.adjustable", mobile = "iphone" }

public struct Ligne: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var nom: String
    public var icone: Icone
    /// Le numéro que les gens composent, s’il est connu.
    public var numero: String
    /// Ce qui précède « @ » dans l’adresse de la ligne.
    public var utilisateur: String
    /// Le nom pour s’identifier, quand il est différent.
    public var identifiant: String
    public var domaine: String
    /// « hôte » ou « hôte:port ». Vide : le domaine sert de serveur.
    public var serveurs: [String]
    public var messagerie = ""
    public var sonne = true
    public var deuxieme = true
    public var horaires: Horaires?
    public var reglages = Reglages()
    public var chemin: Chemin?
    /// Le format que l’opérateur a accepté, appris au premier appel.
    public var formatAppris: FormatNumero?

    public init(nom: String, icone: Icone = .maison, numero: String = "", utilisateur: String, identifiant: String, domaine: String, serveurs: [String] = []) {
        self.nom = nom; self.icone = icone; self.numero = numero; self.utilisateur = utilisateur; self.identifiant = identifiant; self.domaine = domaine; self.serveurs = serveurs
    }
    public var affiche: String { numero.isEmpty ? (utilisateur.count <= 5 ? "Poste \(utilisateur)" : Numeros.joli(utilisateur, pays: reglages.pays)) : Numeros.joli(numero, pays: reglages.pays) }
    public var format: FormatNumero { reglages.format == .automatique ? formatAppris ?? .automatique : reglages.format }
}
