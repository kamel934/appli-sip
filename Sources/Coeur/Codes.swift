import Foundation

/// Les codes d’une ligne, tels que l’opérateur les donne : collés en vrac, scannés ou tapés.
public struct Codes: Codable, Equatable, Sendable {
    public var nom = ""
    public var numero = ""
    public var utilisateur = ""
    public var identifiant = ""
    public var motDePasse = ""
    public var domaine = ""
    public var serveurs: [String] = []
    public var transport: Transport?
    public init() {}

    public var complets: Bool { !(utilisateur.isEmpty && identifiant.isEmpty) && !motDePasse.isEmpty && !(domaine.isEmpty && serveurs.isEmpty) }
    public var manque: [String] {
        (utilisateur.isEmpty && identifiant.isEmpty ? ["l’identifiant"] : []) + (motDePasse.isEmpty ? ["le mot de passe"] : []) + (domaine.isEmpty && serveurs.isEmpty ? ["le serveur"] : [])
    }

    private enum Champ { case nom, numero, utilisateur, identifiant, motDePasse, domaine, serveur, transport, port }

    /// L’ordre compte : « nom d’utilisateur » avant « nom », « mot de passe d’authentification » avant « authentification ».
    private static let mots: [(Champ, [String])] = [
        (.motDePasse, ["mot de passe", "motdepasse", "password", "passwd", "secret", "mdp", "pass"]),
        (.identifiant, ["auth", "nom d identification"]),
        (.transport, ["transport", "protocole", "protocol"]),
        (.serveur, ["proxy", "server", "serveur", "registrar", "hote", "host", "p cscf", "outbound"]),
        (.domaine, ["domain", "domaine", "realm"]),
        (.utilisateur, ["username", "user name", "user", "utilisateur", "identifiant", "login", "compte", "account", "extension", "poste", "sip id"]),
        (.numero, ["numero", "number", "telephone", "phone", "ligne", "did", "caller id", "display name", "nom affiche"]),
        (.port, ["port"]),
        (.nom, ["nom", "name", "label", "libelle"]),
    ]

    private static func champ(_ cle: String) -> Champ? {
        let c = " " + Recherche.net(cle).map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") + " "
        guard c.count <= 42 else { return nil }
        return mots.first { $0.1.contains { c.contains(" " + $0) } }?.0
    }

    public init(texte: String) {
        self.init()
        let t = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        if let c = Partage.lit(t) { self = c; return }
        if lisAdresse(t) { return }
        var enCours: Champ?, port = ""
        for brut in t.replacingOccurrences(of: "\u{00A0}", with: " ").components(separatedBy: .newlines) {
            let l = brut.trimmingCharacters(in: CharacterSet(charactersIn: " \t•-*·\"',{}|"))
            guard !l.isEmpty else { continue }
            // « clé : valeur », « clé = valeur » ou « clé<tabulation>valeur ». Un « : » suivi de chiffres est un port, pas une clé.
            // Un nom de serveur, « un.exemple.com:5062 », n’en est pas une non plus.
            var valeur = l, secret = brut.trimmingCharacters(in: .whitespaces)
            if let i = brut.firstIndex(where: { $0 == ":" || $0 == "=" || $0 == "\t" }), !brut[..<i].contains("."), let c = Self.champ(String(brut[..<i])) {
                enCours = c; secret = brut[brut.index(after: i)...].trimmingCharacters(in: .whitespaces)
                valeur = secret.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"',"))
            } else if enCours == .motDePasse {
            } else if let c = Self.champ(l), !l.contains("."), !l.contains("@"), l.rangeOfCharacter(from: .decimalDigits) == nil {
                // La valeur est sur la ligne suivante.
                enCours = c; continue
            }
            guard let champ = enCours, !valeur.isEmpty else { continue }
            if valeur.hasPrefix("("), champ != .motDePasse { continue }
            switch champ {
            case .nom: if nom.isEmpty { nom = valeur }
            case .numero: if numero.isEmpty { numero = valeur }
            case .utilisateur: if utilisateur.isEmpty { utilisateur = valeur }
            case .identifiant: if identifiant.isEmpty { identifiant = valeur }
            // Jamais nettoyé au-delà des espaces : tout peut compter dans un mot de passe.
            case .motDePasse: if motDePasse.isEmpty { motDePasse = secret }
            case .domaine: if domaine.isEmpty { domaine = Self.hote(valeur) }
            case .transport: transport = Transport.allCases.first { valeur.uppercased().contains($0.rawValue) }
            case .port: port = valeur.filter(\.isNumber)
            case .serveur:
                for h in valeur.split(whereSeparator: { $0 == "," || $0 == ";" || $0 == " " }).map({ Self.hote(String($0)) }) where h.contains(".") || h == "localhost" { if !serveurs.contains(h) { serveurs.append(h) } }
            }
            // Seuls les serveurs tiennent sur plusieurs lignes.
            if champ != .serveur { enCours = nil }
        }
        if !port.isEmpty, port != "5060" { serveurs = serveurs.map { $0.contains(":") ? $0 : $0 + ":" + port }; if serveurs.isEmpty, !domaine.isEmpty { serveurs = [domaine + ":" + port] } }
        range()
    }

    /// Sans « sip: », sans point final ni paramètres.
    public static func hote(_ t: String) -> String {
        var h = t.trimmingCharacters(in: .whitespaces)
        for p in ["sips:", "sip:", "https://", "http://"] where h.lowercased().hasPrefix(p) { h = String(h.dropFirst(p.count)) }
        h = String(h.prefix { $0 != ";" && $0 != "/" && $0 != " " && $0 != ">" })
        if h.hasPrefix("[") { return h.lowercased() }
        let m = h.split(separator: ":", omittingEmptySubsequences: false)
        var nom = String(m.first ?? "")
        while nom.hasSuffix(".") { nom.removeLast() }
        return (m.count == 2 && Int(m[1]) != nil ? nom + ":" + m[1] : nom).lowercased()
    }

    /// « sip:1001:secret@sip.example.com:5060;transport=tcp »
    private mutating func lisAdresse(_ t: String) -> Bool {
        let bas = t.lowercased()
        guard !t.contains("\n"), bas.hasPrefix("sip:") || bas.hasPrefix("sips:"), let a = t.lastIndex(of: "@") else { return false }
        let qui = t[t.index(after: t.firstIndex(of: ":")!)..<a].split(separator: ":", maxSplits: 1)
        utilisateur = qui.first.map { String($0).removingPercentEncoding ?? String($0) } ?? ""
        motDePasse = qui.count > 1 ? String(qui[1]).removingPercentEncoding ?? String(qui[1]) : ""
        let h = Self.hote(String(t[t.index(after: a)...]))
        domaine = String(h.split(separator: ":")[0]); if h.contains(":") { serveurs = [h] }
        transport = Transport.allCases.first { bas.contains("transport=" + $0.rawValue.lowercased()) } ?? (bas.hasPrefix("sips:") ? .tls : nil)
        range()
        return true
    }

    /// Remet chaque chose à sa place : « 1001@sip.example.com » contient aussi le domaine.
    public mutating func range() {
        for p in ["sip:", "sips:"] where utilisateur.lowercased().hasPrefix(p) { utilisateur = String(utilisateur.dropFirst(p.count)) }
        if utilisateur.isEmpty { utilisateur = identifiant }
        if domaine.isEmpty, serveurs.isEmpty, let a = utilisateur.lastIndex(of: "@") { domaine = Self.hote(String(utilisateur[utilisateur.index(after: a)...])) }
        if domaine.isEmpty, let s = serveurs.first { domaine = s.hasPrefix("[") ? s : String(s.split(separator: ":")[0]) }
        if domaine.contains(":"), !domaine.hasPrefix("[") { if serveurs.isEmpty { serveurs = [domaine] }; domaine = String(domaine.split(separator: ":")[0]) }
        // « Display name : +33… » est un numéro, « Display name : Accueil » un nom.
        if Numeros.net(numero).count < 3 { if nom.isEmpty { nom = numero }; numero = "" }
    }

    /// Les identités à essayer, de la plus probable à la moins probable. Chez certains opérateurs, l’adresse de la ligne est le numéro, et le nom d’utilisateur ne sert qu’à s’identifier.
    public var identites: [(utilisateur: String, identifiant: String)] {
        var l: [(String, String)] = []
        let ajoute = { (u: String, i: String) in if !u.isEmpty, !l.contains(where: { $0 == (u, i) }) { l.append((u, i)) } }
        let brut = utilisateur, auth = identifiant.isEmpty ? brut : identifiant
        if let a = brut.lastIndex(of: "@") {
            let court = String(brut[..<a]), chezLui = brut[brut.index(after: a)...].lowercased() == domaine.lowercased()
            if chezLui { ajoute(court, identifiant.isEmpty ? court : identifiant); ajoute(court, brut) } else {
                if let e = Numeros.complet(numero) { ajoute(e, auth); ajoute("0" + e.dropFirst(3), auth) }
                ajoute(court, auth); ajoute(court, court)
            }
        } else {
            ajoute(brut, auth)
            if auth != brut { ajoute(brut, brut) }
            if let e = Numeros.complet(numero), e != brut { ajoute(e, auth) }
        }
        return l.map { (utilisateur: $0.0, identifiant: $0.1) }
    }

    /// Le nom proposé : celui des codes, sinon « Maison » ou « Bureau ».
    public func ligne(_ i: (utilisateur: String, identifiant: String), nom propose: String, icone: Icone) -> Ligne {
        let vrai = Numeros.complet(numero) != nil ? numero : Numeros.complet(i.utilisateur) != nil ? i.utilisateur : ""
        var l = Ligne(nom: propose, icone: icone, numero: vrai, utilisateur: i.utilisateur, identifiant: i.identifiant, domaine: domaine, serveurs: serveurs)
        l.reglages.transport = transport
        return l
    }
}

/// Une ligne qui passe d’un iPhone à l’autre dans un QR code.
public enum Partage {
    static let debut = "lignesip:"
    public static func texte(_ l: Ligne, motDePasse: String) -> String {
        var c = Codes()
        c.nom = l.nom; c.numero = l.numero; c.utilisateur = l.utilisateur; c.identifiant = l.identifiant; c.motDePasse = motDePasse; c.domaine = l.domaine; c.serveurs = l.serveurs; c.transport = l.reglages.transport
        return debut + ((try? JSONEncoder().encode(c)) ?? Data()).base64EncodedString()
    }
    static func lit(_ t: String) -> Codes? {
        guard t.hasPrefix(debut), let d = Data(base64Encoded: String(t.dropFirst(debut.count))) else { return nil }
        return try? JSONDecoder().decode(Codes.self, from: d)
    }
}

/// Les opérateurs dont le serveur est connu. Pour les autres, il est dans les codes.
public struct Operateur: Identifiable, Sendable {
    public let nom: String
    public let serveur: String
    public var id: String { nom }
    public static let connus = [
        Operateur(nom: "OVHcloud", serveur: "sip3.ovh.fr"),
        Operateur(nom: "Zadarma", serveur: "sip.zadarma.com"),
        Operateur(nom: "VoIP.ms", serveur: "paris1.voip.ms"),
    ]
}
