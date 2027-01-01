import Foundation

/// Un point d’entrée possible chez l’opérateur.
public struct Entree: Hashable, Sendable {
    public var hote: String
    public var port: Int
    public var transport: Transport
    public init(hote: String, port: Int, transport: Transport) { self.hote = hote; self.port = port; self.transport = transport }
}

/// Le temps de réponse d’un serveur de l’opérateur, en millisecondes.
public struct DelaiServeur: Hashable, Sendable, Identifiable {
    public let nom: String
    public var delai: Int?
    /// Vrai quand on a cessé de l’attendre.
    public var muet = false
    public var id: String { nom }
    public init(nom: String, delai: Int? = nil, muet: Bool = false) { self.nom = nom; self.delai = delai; self.muet = muet }
    /// Garde le plus rapide : un même serveur a souvent plusieurs entrées.
    public mutating func note(_ d: Double) { delai = min(delai ?? .max, Int(d.rounded())); muet = false }
    public func est(_ c: Chemin?) -> Bool { c.map { nom == $0.hote || nom == "\($0.hote):\($0.port)" } ?? false }
}

public enum Chemins {
    /// Ce qu’il faut sonder. Le chiffrement d’abord, puis UDP : chez certains opérateurs, TCP répond mais les appels reçus n’arrivent jamais.
    public static func entrees(serveurs: [String], domaine: String, transport: Transport?) -> [Entree] {
        let hotes = serveurs.isEmpty ? [domaine] : serveurs
        return hotes.filter { !$0.isEmpty }.flatMap { h -> [Entree] in
            let (nom, port) = separe(h)
            return (transport.map { [$0] } ?? [.tls, .udp, .tcp]).map { Entree(hote: nom, port: port ?? $0.port, transport: $0) }
        }
    }
    public static func separe(_ h: String) -> (String, Int?) {
        if h.hasPrefix("["), let f = h.firstIndex(of: "]") { return (String(h[h.index(after: h.startIndex)..<f]), Int(h[h.index(after: f)...].dropFirst())) }
        let m = h.split(separator: ":")
        return m.count == 2 ? (String(m[0]), Int(m[1])) : (h, nil)
    }

    /// Vrai pour une adresse de retour que seul le réseau de l’opérateur connaît : un nom interne, ou une adresse privée alors qu’il nous parle depuis internet. `source` est l’adresse, en chiffres, d’où vient vraiment son message.
    public static func adresseInterne(_ hote: String, source: String) -> Bool {
        let h = hote.trimmingCharacters(in: ["[", "]"])
        guard h != source else { return false }
        guard h.contains(":") || h.allSatisfy({ $0.isNumber || $0 == "." }) else { return true }
        return privee(h) && !privee(source)
    }
    /// À qui demander l’adresse sous laquelle internet voit cet iPhone. Sans elle, l’opérateur envoie la voix à une adresse que seule la box connaît, et personne ne s’entend.
    /// Inutile quand le serveur est sur place, chez soi ou au bureau : il faut alors garder l’adresse du réseau local.
    public static func passage(_ r: Reglages, surPlace: Bool) -> [String] {
        let habituels = ["stun.l.google.com:19302", "stun.cloudflare.com:3478"], choisi = r.serveurPassage.trimmingCharacters(in: .whitespaces)
        return switch r.passage {
        case .automatique: surPlace ? [] : habituels
        case .stun: choisi.isEmpty ? habituels : [choisi]
        case .turn, .rien: []
        }
    }
    /// Vrai pour une adresse, en chiffres, qui n’existe que sur un réseau privé.
    public static func privee(_ a: String) -> Bool {
        if a.contains(":") { let b = a.lowercased(); return b == "::1" || ["fc", "fd", "fe8", "fe9", "fea", "feb"].contains { b.hasPrefix($0) } }
        let n = a.split(separator: ".").compactMap { Int($0) }
        guard n.count == 4 else { return false }
        return n[0] == 10 || n[0] == 127 || (n[0], n[1]) == (192, 168) || (n[0], n[1]) == (169, 254) || (n[0] == 172 && (16...31).contains(n[1])) || (n[0] == 100 && (64...127).contains(n[1]))
    }

    /// Un serveur par ligne à l’écran. Son port n’est écrit que s’il faut distinguer deux entrées du même nom.
    public static func serveurs(_ e: [Entree]) -> [DelaiServeur] {
        var vus: Set<String> = []
        return e.map { nom($0.hote, $0.port, parmi: e) }.filter { vus.insert($0).inserted }.map { DelaiServeur(nom: $0) }
    }
    public static func nom(_ hote: String, _ port: Int, parmi e: [Entree]) -> String {
        let plusieurs = Dictionary(grouping: e.filter { $0.hote == hote }, by: \.transport).values.contains { Set($0.map(\.port)).count > 1 }
        return plusieurs ? "\(hote):\(port)" : hote
    }

    /// Les réponses obtenues, de la meilleure à la moins bonne.
    public static func range(_ l: [(chemin: Chemin, delai: Double)]) -> [(chemin: Chemin, delai: Double)] {
        let rang: [Transport: Int] = [.tls: 0, .udp: 1, .tcp: 2]
        return l.sorted { ($0.chemin.transport == $1.chemin.transport ? 0 : rang[$0.chemin.transport]! - rang[$1.chemin.transport]!, $0.delai) < (0, $1.delai) }
    }

    /// Une question sans conséquence, à laquelle tout serveur SIP répond.
    public static func question(_ e: Entree, local: String, jeton: String) -> String {
        let h = e.hote.contains(":") ? "[\(e.hote)]" : e.hote
        return ["OPTIONS sip:\(h):\(e.port) SIP/2.0", "Via: SIP/2.0/\(e.transport.rawValue) \(local);rport;branch=z9hG4bK\(jeton)", "Max-Forwards: 70", "From: <sip:essai@\(h)>;tag=\(jeton)", "To: <sip:\(h)>", "Call-ID: \(jeton)", "CSeq: 1 OPTIONS", "Contact: <sip:essai@\(local)>", "Accept: application/sdp", "Content-Length: 0", "", ""].joined(separator: "\r\n")
    }
    /// Certains opérateurs ignorent la question. Aucun n’ignore une inscription : celle-ci, sans adresse de retour, ne change rien chez eux.
    public static func relance(_ e: Entree, local: String, jeton: String, identite: String) -> String {
        let domaine = identite.split(separator: "@").last.map(String.init) ?? e.hote, h = domaine.contains(":") && !domaine.hasPrefix("[") ? "[\(domaine)]" : domaine
        return ["REGISTER sip:\(h) SIP/2.0", "Via: SIP/2.0/\(e.transport.rawValue) \(local);rport;branch=z9hG4bKr\(jeton)", "Max-Forwards: 70", "From: <sip:\(identite)>;tag=r\(jeton)", "To: <sip:\(identite)>", "Call-ID: r\(jeton)", "CSeq: 1 REGISTER", "Content-Length: 0", "", ""].joined(separator: "\r\n")
    }
    public static func estUneReponse(_ d: Data) -> Bool { d.starts(with: Data("SIP/2.0 ".utf8)) }
}

/// Pourquoi un appel n’a pas abouti, dit simplement.
public enum Echec: String, Codable, Sendable {
    case occupe, inexistant, refus, reseau, absent, panne
    public init(code: Int) {
        self = switch code {
        case 486, 600: .occupe
        case 404, 410, 484, 604: .inexistant
        case 401, 402, 403, 407, 488, 603, 606: .refus
        case 408, 480, 487: .absent
        case 502, 503: .panne
        default: code >= 500 ? .panne : .refus
        }
    }
    public var titre: String {
        switch self {
        case .occupe: "Occupé"
        case .inexistant: "Numéro inexistant"
        case .refus: "Refusé par l’opérateur"
        case .reseau: "Pas d’internet"
        case .absent: "Pas de réponse"
        case .panne: "L’opérateur ne répond pas"
        }
    }
    public var conseil: String {
        switch self {
        case .occupe: "La personne est déjà en ligne."
        case .inexistant: "Vérifie les chiffres, puis recommence."
        case .refus: "Cette ligne ne peut pas appeler ce numéro."
        case .reseau: "Vérifie le Wi-Fi ou la 4G, ou passe par ton forfait."
        case .absent: "La personne n’a pas décroché."
        case .panne: "Réessaie dans un instant, ou passe par ton forfait."
        }
    }
}
