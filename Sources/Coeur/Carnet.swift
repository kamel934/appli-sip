import Foundation

public struct Numero: Codable, Hashable, Sendable {
    public var type: String
    public var valeur: String
    public init(_ type: String, _ valeur: String) { self.type = type; self.valeur = valeur }
}

public struct Personne: Identifiable, Hashable, Sendable {
    public var id: String
    public var nom: String
    public var detail: String
    public var societe: Bool
    public var numeros: [Numero]
    public init(id: String, nom: String, detail: String = "", societe: Bool = false, numeros: [Numero]) { self.id = id; self.nom = nom; self.detail = detail; self.societe = societe; self.numeros = numeros }

    public var court: String { societe ? nom : String(nom.split(separator: " ").first ?? "") }
    public var initiales: String { nom.split(separator: " ").prefix(2).compactMap { $0.first(where: \.isLetter) }.map { String($0).uppercased() }.joined() }
}

public enum Recherche {
    /// Une lettre pour une lettre : la position trouvée vaut aussi dans le nom d’origine.
    public static func net(_ t: String) -> String {
        String(t.map { c in String(c).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR")).first ?? c })
    }
    public static func trouve(_ q: String, dans t: String) -> Range<Int>? {
        let q = Array(net(q.trimmingCharacters(in: .whitespaces))), l = Array(net(t))
        guard !q.isEmpty, l.count >= q.count else { return nil }
        return (0...(l.count - q.count)).first { Array(l[$0..<($0 + q.count)]) == q }.map { $0..<($0 + q.count) }
    }

    private static let clavier: [Character: Character] = Dictionary(uniqueKeysWithValues: zip("abcdefghijklmnopqrstuvwxyz", "22233344455566677778889999"))
    /// Les lettres d’un nom telles qu’on les tape au clavier d’un téléphone.
    static func touches(_ nom: String) -> [Character] { net(nom).map { clavier[$0] ?? ($0.isNumber ? $0 : " ") } }

    public struct Trouve: Identifiable, Sendable {
        public let personne: Personne
        /// Les lettres du nom qui correspondent, s’il a été trouvé par son nom.
        public let lettres: Range<Int>?
        public let numero: Numero
        public var id: String { personne.id }
    }

    /// 62 trouve Nadia et Maman ; 0639 trouve un numéro.
    public static func parTouches(_ tape: String, _ l: [Personne], pays: String = "33") -> [Trouve] {
        let n = Numeros.net(tape)
        guard !n.isEmpty, !n.contains("*"), !n.contains("#") else { return [] }
        let chiffres = Array(n), national = n.hasPrefix("+" + pays) ? "0" + n.dropFirst(pays.count + 1) : n.hasPrefix("00" + pays) ? "0" + n.dropFirst(pays.count + 2) : n
        var parNom: [Trouve] = [], parNumero: [Trouve] = []
        for p in l {
            guard let premier = p.numeros.first else { continue }
            let t = touches(p.nom)
            if !n.hasPrefix("+"), t.count >= chiffres.count, let i = (0...(t.count - chiffres.count)).first(where: { ($0 == 0 || t[$0 - 1] == " ") && Array(t[$0..<($0 + chiffres.count)]) == chiffres }) {
                parNom.append(Trouve(personne: p, lettres: i..<(i + chiffres.count), numero: premier))
            } else if let m = p.numeros.first(where: { x in
                let v = Numeros.net(x.valeur)
                if v.hasPrefix(n) { return true }
                guard let e = Numeros.complet(v, pays: pays) else { return false }
                return e.hasPrefix(n) || (e.hasPrefix("+" + pays) && ("0" + e.dropFirst(pays.count + 1)).hasPrefix(national))
            }) { parNumero.append(Trouve(personne: p, lettres: nil, numero: m)) }
        }
        return parNom + parNumero
    }
}

public enum Sens: String, Codable, Sendable { case entrant, sortant, manque, refuse }

public struct Appel: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var numero: String
    /// Le nom donné par le réseau, pour quelqu’un qui n’est pas dans les contacts.
    public var nom: String
    public var sens: Sens
    public var date: Date
    /// En secondes, zéro si personne n’a décroché.
    public var duree: Int
    public var ligne: UUID?
    public var echec: Echec?
    public var enregistrement: String?
    public var vu: Bool
    public init(numero: String, nom: String = "", sens: Sens, date: Date, duree: Int = 0, ligne: UUID?, echec: Echec? = nil, enregistrement: String? = nil, vu: Bool = true) {
        self.numero = numero; self.nom = nom; self.sens = sens; self.date = date; self.duree = duree; self.ligne = ligne; self.echec = echec; self.enregistrement = enregistrement; self.vu = vu
    }
    public var resume: String {
        switch sens {
        case .manque: "Manqué"
        case .refuse: "Refusé"
        case .sortant where duree == 0: echec?.titre ?? "Sans réponse"
        default: Duree.dite(duree)
        }
    }
}

public enum Duree {
    public static func dite(_ s: Int) -> String { s < 60 ? "\(s) s" : s < 3600 ? "\(Int((Double(s) / 60).rounded())) min" : "\(s / 3600) h" + (s % 3600 / 60 == 0 ? "" : String(format: " %02d", s % 3600 / 60)) }
    public static func montre(_ s: Int) -> String { s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60) }
}

public enum Historique {
    /// Des appels manqués de suite de la même personne ne font qu’une ligne.
    public struct Groupe: Identifiable, Sendable {
        public var appels: [Appel]
        public var id: UUID { appels[0].id }
        public var dernier: Appel { appels[0] }
    }
    public struct Jour: Identifiable, Sendable {
        public let titre: String
        public let groupes: [Groupe]
        public var id: String { titre }
    }

    public static func jours(_ l: [Appel], maintenant: Date = .now, calendrier c: Calendar = .current, pays: String = "33") -> [Jour] {
        var r: [(String, [Groupe])] = []
        for a in l.sorted(by: { $0.date > $1.date }) {
            let t = titre(a.date, maintenant, c)
            if r.last?.0 != t { r.append((t, [])) }
            let i = r.count - 1
            if let g = r[i].1.last, a.sens == .manque, g.dernier.sens == .manque, g.dernier.ligne == a.ligne, Numeros.cle(g.dernier.numero, pays: pays) == Numeros.cle(a.numero, pays: pays) { r[i].1[r[i].1.count - 1].appels.append(a) } else { r[i].1.append(Groupe(appels: [a])) }
        }
        return r.map { Jour(titre: $0.0, groupes: $0.1) }
    }
    static func titre(_ d: Date, _ m: Date, _ c: Calendar) -> String {
        let n = c.dateComponents([.day], from: c.startOfDay(for: d), to: c.startOfDay(for: m)).day ?? 0
        return n <= 0 ? "Aujourd’hui" : n == 1 ? "Hier" : n < 7 ? "Cette semaine" : n < 31 ? "Ce mois-ci" : "Plus ancien"
    }
}

public struct Note: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    /// La clé d’un numéro de la personne.
    public var cle: String
    public var texte: String
    public var date: Date
    public init(cle: String, texte: String, date: Date = .now) { self.cle = cle; self.texte = texte; self.date = date }
}

/// Le nombre de messages annoncé par l’opérateur : « Voice-Message: 2/8 (0/0) ».
public enum Messagerie {
    public static func nouveaux(_ corps: String) -> Int {
        let l = corps.lowercased().components(separatedBy: .newlines)
        if let v = l.first(where: { $0.hasPrefix("voice-message:") }), let n = Int(v.dropFirst(14).trimmingCharacters(in: .whitespaces).prefix { $0.isNumber }) { return n }
        return l.contains { $0.hasPrefix("messages-waiting:") && $0.contains("yes") } ? 1 : 0
    }
    /// Le compte de messagerie, quand l’opérateur le donne.
    public static func compte(_ corps: String) -> String {
        guard let l = corps.components(separatedBy: .newlines).first(where: { $0.lowercased().hasPrefix("message-account:") }) else { return "" }
        return AdresseSIP(String(l.dropFirst(16))).utilisateur
    }
}

/// Ce qui part dans un rapport : jamais un mot de passe, jamais un numéro entier.
public enum Rapport {
    public static func masque(_ t: String, secrets: [String]) -> String {
        var r = t
        for s in secrets where s.count > 2 { r = r.replacingOccurrences(of: s, with: "•••") }
        r = r.replacing(/(?i)((?:proxy-)?authorization|(?:www|proxy)-authenticate):.*/) { "\($0.1): •••" }
        return r.replacing(/\+?\d{6,}/) { "•••" + $0.0.suffix(2) }
    }
}
