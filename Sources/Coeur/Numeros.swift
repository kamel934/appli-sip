import Foundation

/// Un pays, avec son indicatif et ses numéros d’urgence.
public struct Pays: Codable, Hashable, Sendable, Identifiable {
    public let nom: String
    public let indicatif: String
    public let urgences: Set<String>
    public var id: String { indicatif }

    public static let tous: [Pays] = [
        Pays(nom: "France", indicatif: "33", urgences: ["15", "17", "18", "112", "114", "115", "119", "191", "196", "197"]),
        Pays(nom: "Belgique", indicatif: "32", urgences: ["100", "101", "112"]),
        Pays(nom: "Suisse", indicatif: "41", urgences: ["112", "117", "118", "144"]),
        Pays(nom: "Allemagne", indicatif: "49", urgences: ["110", "112"]),
        Pays(nom: "Royaume-Uni", indicatif: "44", urgences: ["112", "999"]),
        Pays(nom: "Algérie", indicatif: "213", urgences: ["14", "17", "112", "1021", "1548"]),
        Pays(nom: "Maroc", indicatif: "212", urgences: ["15", "19", "112", "177"]),
    ]
    public static func avec(_ indicatif: String) -> Pays { tous.first { $0.indicatif == indicatif } ?? tous[0] }
}

/// La façon dont l’opérateur veut recevoir les numéros.
public enum FormatNumero: String, Codable, CaseIterable, Sendable, Identifiable {
    case automatique, national, plus, zeros, nu
    public var id: String { rawValue }
}

public enum Numeros {
    /// Ne garde que ce qui se compose.
    public static func net(_ t: String) -> String {
        var r = ""
        for c in t where c.isASCII && (c.isNumber || c == "*" || c == "#" || (c == "+" && r.isEmpty)) { r.append(c) }
        return r
    }

    /// « accueil » ou « bob12 » : un nom, pas un numéro.
    public static func estUnNom(_ t: String) -> Bool { t.contains(where: \.isLetter) }

    /// Le numéro complet avec son indicatif, ou `nil` pour un poste, un numéro court ou un code en « * ».
    public static func complet(_ t: String, pays: String = "33") -> String? {
        let n = net(t)
        guard !estUnNom(t), !n.contains("*"), !n.contains("#") else { return nil }
        if n.hasPrefix("+") { return n.count >= 9 ? n : nil }
        if n.hasPrefix("00") { return n.count >= 11 ? "+" + n.dropFirst(2) : nil }
        if n.hasPrefix("0"), n.count >= 9 { return "+" + pays + n.dropFirst() }
        // Certains opérateurs présentent 33199… sans rien devant.
        if n.hasPrefix(pays), n.count == pays.count + 9 { return "+" + n }
        return nil
    }

    /// Ce que l’on envoie à l’opérateur. Un poste, un numéro court ou un code part toujours tel quel.
    public static func compose(_ t: String, format: FormatNumero, pays: String = "33", sortie: String = "") -> String {
        if estUnNom(t) { return t.trimmingCharacters(in: .whitespaces) }
        let n = net(t)
        guard let e = complet(n, pays: pays) else { return n }
        let chez = e.hasPrefix("+" + pays)
        let corps: String = switch format {
        case .automatique: n
        case .national: chez ? "0" + e.dropFirst(pays.count + 1) : "00" + e.dropFirst()
        case .plus: e
        case .zeros: "00" + e.dropFirst()
        case .nu: String(e.dropFirst())
        }
        return sortie + corps
    }

    /// Quand l’opérateur ne connaît pas le numéro sous cette forme, celles qui restent à essayer.
    public static func autresFormats(_ t: String, pays: String = "33") -> [FormatNumero] {
        let n = net(t)
        guard complet(n, pays: pays) != nil else { return [] }
        return ([.national, .plus, .zeros, .nu] as [FormatNumero]).filter { compose(n, format: $0, pays: pays) != n }
    }

    /// Deux écritures du même numéro donnent la même clé.
    public static func cle(_ t: String, pays: String = "33") -> String { complet(t, pays: pays) ?? (estUnNom(t) || net(t).isEmpty ? t.lowercased() : net(t)) }

    /// 06 39 98 41 07, +32 2 123 45 67, 3900, 204.
    public static func joli(_ t: String, pays: String = "33") -> String {
        let n = net(t)
        guard !n.isEmpty, !estUnNom(t) else { return t }
        guard let e = complet(n, pays: pays) else { return n }
        if e.hasPrefix("+" + pays) { return paires("0" + e.dropFirst(pays.count + 1)) }
        let ind = Pays.tous.map(\.indicatif).first { e.hasPrefix("+" + $0) } ?? String(e.dropFirst().prefix(2))
        let reste = String(e.dropFirst(ind.count + 1))
        return "+" + ind + " " + (reste.count % 2 == 1 ? String(reste.prefix(1)) + " " + paires(String(reste.dropFirst())) : paires(reste))
    }

    /// Pendant que l’on tape : les chiffres se rangent deux par deux dès qu’ils forment un numéro.
    public static func enTapant(_ n: String) -> String {
        if n.hasPrefix("+33"), n.count > 3 { let r = n.dropFirst(3); return "+33 " + r.prefix(1) + (r.count > 1 ? " " + paires(String(r.dropFirst())) : "") }
        guard n.hasPrefix("0"), n.count > 2, n.allSatisfy(\.isNumber) else { return n }
        return paires(n)
    }

    static func paires(_ t: String) -> String {
        var r = ""
        for (i, c) in t.enumerated() { if i > 0, i.isMultiple(of: 2) { r.append(" ") }; r.append(c) }
        return r
    }

    /// Les tranches réservées en France aux plateformes de démarchage.
    static let demarchage = ["162", "163", "270", "271", "377", "378", "424", "425", "568", "569", "948", "949", "9475", "9476", "9477", "9478", "9479"]
    public static func estDuDemarchage(_ t: String) -> Bool {
        guard let e = complet(t), e.hasPrefix("+33") else { return false }
        return demarchage.contains { e.dropFirst(3).hasPrefix($0) }
    }

    public static func estMasque(_ t: String) -> Bool { ["", "anonymous", "unknown", "unavailable", "restricted", "private"].contains(t.lowercased()) }
}

/// « "Nadia" <sip:0639984107@sip.example.com;user=phone> »
public struct AdresseSIP: Equatable, Sendable {
    public var nom: String
    public var utilisateur: String
    public var domaine: String

    public init(_ t: String) {
        var reste = Substring(t.trimmingCharacters(in: .whitespaces)), nom = ""
        if let o = reste.firstIndex(of: "<") {
            nom = reste[..<o].trimmingCharacters(in: CharacterSet(charactersIn: "\" ")).replacingOccurrences(of: "\\\"", with: "\"")
            reste = reste[reste.index(after: o)...]
            if let f = reste.firstIndex(of: ">") { reste = reste[..<f] }
        }
        for p in ["sips:", "sip:", "tel:"] where reste.lowercased().hasPrefix(p) { reste = reste.dropFirst(p.count); break }
        let morceaux = reste.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        let coupe: (Substring) -> String = { s in String(s.prefix { $0 != ";" && $0 != "?" }) }
        let u = morceaux.count > 1 ? coupe(morceaux[0]) : (t.lowercased().contains("tel:") ? coupe(reste) : "")
        utilisateur = u.removingPercentEncoding ?? u
        domaine = morceaux.count > 1 ? coupe(morceaux[1]) : (utilisateur.isEmpty ? coupe(reste) : "")
        self.nom = nom
    }

    /// Un « # » ou un espace casserait l’adresse.
    public static func echappe(_ utilisateur: String) -> String {
        utilisateur.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()&=+$,;?/")) ?? utilisateur
    }
}
