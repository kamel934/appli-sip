import Coeur
import Foundation

/// Des écrans remplis de personnes et de numéros inventés, pour les photographier et les essayer. Rien n’est lu ni gardé.
enum Demo {
    static var voulue: String? { ProcessInfo.processInfo.environment["DEMO"] }
    private static let gens = [
        Personne(id: "1", nom: "Nadia Ferhat", numeros: [Numero("Mobile", "0639984107")]), Personne(id: "2", nom: "Maman", detail: "Famille", numeros: [Numero("Fixe", "0465712036"), Numero("Mobile", "0639981270")]),
        Personne(id: "3", nom: "Cabinet Lumen", detail: "Comptable", societe: true, numeros: [Numero("Standard", "0199006312")]), Personne(id: "4", nom: "Garage Sorel", societe: true, numeros: [Numero("Atelier", "0261910855")]),
        Personne(id: "5", nom: "Yanis Toumi", numeros: [Numero("Mobile", "0639987720")]), Personne(id: "6", nom: "Inès Caron", numeros: [Numero("Mobile", "0639981564")]), Personne(id: "7", nom: "Théo Lassalle", numeros: [Numero("Mobile", "0639982246")]),
        Personne(id: "8", nom: "Mathis Renaud", numeros: [Numero("Mobile", "0639985381")]), Personne(id: "9", nom: "Nathalie Perrin", numeros: [Numero("Mobile", "0639983095")]), Personne(id: "10", nom: "Pharmacie des Halles", societe: true, numeros: [Numero("Fixe", "0199004890")]),
    ]
    static func telephone(_ d: String) -> Telephone {
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("demo-\(UUID().uuidString).json"), donnees = Donnees(fichier: f)
        // « sip » : une vraie connexion au faux opérateur, avec des contacts inventés.
        if d == "sip" { return Telephone(donnees: donnees, carnet: Carnet(demo: gens), reseau: Reseau()) }
        var m = Ligne(nom: "Maison", numero: "0199002740", utilisateur: "0199002740", identifiant: "0199002740", domaine: "sip.example.com"), b = Ligne(nom: "Bureau", icone: .bureau, numero: "0199005206", utilisateur: "0199005206", identifiant: "0199005206", domaine: "pro.example.com")
        let at = Ligne(nom: "Atelier", icone: .atelier, utilisateur: "204", identifiant: "204", domaine: "atelier.example.com")
        m.chemin = Chemin(hote: "sip.example.com", port: 5060, transport: .udp, v6: false); m.messagerie = "123"; b.chemin = Chemin(hote: "pro.example.com", port: 5061, transport: .tls, v6: false); b.messagerie = "*97"; b.horaires = Horaires()
        if d != "vide" { donnees.lignes = d == "panne" ? [m, b, at] : [m, b] }
        let n = Date.now, j = { (x: Double, h: Double) in n.addingTimeInterval(-x * 86400 - h * 3600) }
        donnees.appels = [
            Appel(numero: "0639984107", sens: .entrant, date: j(0, 0.1), duree: 360, ligne: m.id), Appel(numero: "0465712036", sens: .manque, date: j(0, 0.4), ligne: m.id, vu: false), Appel(numero: "0465712036", sens: .manque, date: j(0, 0.5), ligne: m.id, vu: false),
            Appel(numero: "0199006312", sens: .sortant, date: j(0, 0.8), duree: 240, ligne: b.id), Appel(numero: "0162014472", sens: .refuse, date: j(0, 0.9), ligne: m.id), Appel(numero: "0261910855", sens: .entrant, date: j(1, 1), duree: 120, ligne: m.id),
            Appel(numero: "0639987720", sens: .sortant, date: j(1, 2), duree: 180, ligne: b.id), Appel(numero: "0639981564", sens: .entrant, date: j(1, 3), duree: 1080, ligne: b.id), Appel(numero: "0199004890", sens: .sortant, date: j(3, 1), duree: 60, ligne: m.id), Appel(numero: "0465712036", sens: .sortant, date: j(6, 1), duree: 1860, ligne: m.id),
        ]
        donnees.favoris = [("0465712036", "Maman"), ("0639987720", "Yanis Toumi"), ("0639981564", "Inès Caron"), ("0639982246", "Théo Lassalle"), ("0639984107", "Nadia Ferhat")].map { Favori(numero: $0.0, nom: $0.1) }
        donnees.notes = [Note(cle: "+33465712036", texte: "Kiné le 12, l’emmener à 15 h", date: j(2, 0)), Note(cle: "+33465712036", texte: "Ramener le plat bleu", date: j(7, 0)), Note(cle: "+33199006312", texte: "Bilan à signer avant le 15", date: j(9, 0))]
        if d == "sombre" { donnees.prefs.apparence = .sombre }
        let t = Telephone(donnees: donnees, carnet: Carnet(demo: gens), reseau: Reseau(coupe: d == "reseau"), demo: true)
        func appel(_ n: String, _ l: Ligne, _ s: Double, _ f: (EnCours) -> Void = { _ in }) -> EnCours { let a = EnCours(numero: n, nom: t.carnet.nom(n), ligne: l.id, sortant: true); a.phase = .parle; a.depuis = .now.addingTimeInterval(-s); a.codec = .pcma; f(a); return a }
        let hd = { (a: EnCours) in a.codec = .opus; a.chiffree = true }
        let appels: [EnCours] = switch d {
        case "appel": [appel("0639984107", m, 253)]
        case "deux": [appel("0199006312", b, 253, hd), appel("0639984107", b, 65) { $0.attente = true }]
        case "entrant": [EnCours(numero: "0465712036", nom: "Maman", ligne: m.id, sortant: false)]
        case "occupe": [appel("0261910855", m, 0) { $0.depuis = nil; $0.phase = .fini(.occupe) }]
        default: []
        }
        t.montre(appels, etats: [m.id: .prete, b.id: .prete, at.id: .panne(j(0, 0.3))], messages: [m.id: 2], delais: [m.id: 14, b.id: 22], serveurs: [b.id: [DelaiServeur(nom: "pro.example.com", delai: 22), DelaiServeur(nom: "lyon.example.com", delai: 38), DelaiServeur(nom: "secours.example.com", muet: true)]])
        return t
    }
    /// « PAGE » ouvre directement un écran.
    static func place(_ d: String, _ nav: Navigation) {
        let id = { (n: Int) in nav.lignesDemo[n] }
        switch ProcessInfo.processInfo.environment["PAGE"] {
        case "contacts": nav.onglet = .contacts
        case "colle": nav.onglet = .clavier
        case "clavier": nav.onglet = .clavier; nav.tape = "62"
        case "fiche": nav.va(.fiche("0465712036"))
        case "reglages": nav.va(.reglages)
        case "lignes": nav.va(.lignes)
        case "ligne": if let i = id(1) { nav.va(.ligne(i)) }
        case "avance": if let i = id(1) { nav.va(.avance(i)) }
        case "diagnostic": nav.va(.diagnostic)
        case "chercher": nav.onglet = .recherche; nav.recherche = "plat"
        default: break
        }
    }
}
