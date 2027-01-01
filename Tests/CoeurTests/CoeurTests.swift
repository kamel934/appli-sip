import Foundation
import Testing
@testable import Coeur

// Tous les codes et tous les numéros sont inventés : 01 99 00 et 06 39 98 sont réservés aux exemples.

@Suite struct CodesColles {
    @Test func commeCertainsOperateursLesDonnent() {
        let c = Codes(texte: """
        Display name : +33199005206
        Username : NDI0199005206.ABC.THD@operateur.test
        Password : EXEMPLE:123=x
        Domain : ims.exemple.3gppnetwork.org
        Servers : (pick the one with the lowest latency)
        un.p-cscf.operateur.test.:5062
        deux.p-cscf.operateur.test.:5062
        trois.p-cscf.operateur.test.:5062
        """)
        #expect(c.numero == "+33199005206")
        #expect(c.utilisateur == "NDI0199005206.ABC.THD@operateur.test")
        #expect(c.motDePasse == "EXEMPLE:123=x")
        #expect(c.domaine == "ims.exemple.3gppnetwork.org")
        #expect(c.serveurs == ["un.p-cscf.operateur.test:5062", "deux.p-cscf.operateur.test:5062", "trois.p-cscf.operateur.test:5062"])
        #expect(c.complets)
        // L’adresse de la ligne est le numéro ; l’identifiant ne sert qu’à s’identifier.
        #expect(c.identites[0].utilisateur == "+33199005206")
        #expect(c.identites[0].identifiant == "NDI0199005206.ABC.THD@operateur.test")
        #expect(c.identites.map(\.utilisateur).contains("NDI0199005206.ABC.THD"))
    }
    @Test func enFrancais() {
        let c = Codes(texte: "Identifiant : 0033199005206\nMot de passe : p@ss word!\nServeur SIP : sip3.example.com\nPort : 5080")
        #expect(c.utilisateur == "0033199005206"); #expect(c.motDePasse == "p@ss word!")
        #expect(c.serveurs == ["sip3.example.com:5080"]); #expect(c.domaine == "sip3.example.com")
    }
    @Test func laValeurSurLaLigneSuivante() {
        let c = Codes(texte: "Nom d’utilisateur\n1001\nMot de passe\nsecret1\nDomaine\nsip.example.com")
        #expect(c.utilisateur == "1001"); #expect(c.motDePasse == "secret1"); #expect(c.domaine == "sip.example.com")
    }
    @Test func motDePasseDAuthentification() {
        let c = Codes(texte: "SIP User: 204\nAuthentication ID: poste204\nAuthentication password: abc\nOutbound proxy: sip:pbx.example.com:5061;transport=tls\nTransport: TLS")
        #expect(c.utilisateur == "204"); #expect(c.identifiant == "poste204"); #expect(c.motDePasse == "abc")
        #expect(c.serveurs == ["pbx.example.com:5061"]); #expect(c.transport == .tls)
        #expect(c.identites[0].utilisateur == "204"); #expect(c.identites[0].identifiant == "poste204")
    }
    @Test func uneAdresseEntiere() {
        let c = Codes(texte: "sip:1001:sec%40ret@sip.example.com:5070;transport=tcp")
        #expect(c.utilisateur == "1001"); #expect(c.motDePasse == "sec@ret"); #expect(c.domaine == "sip.example.com"); #expect(c.serveurs == ["sip.example.com:5070"]); #expect(c.transport == .tcp)
    }
    @Test func lIdentifiantContientLeDomaine() {
        let c = Codes(texte: "Login: 1001@sip.example.com\nPassword: x1y2")
        #expect(c.domaine == "sip.example.com"); #expect(c.identites[0].utilisateur == "1001"); #expect(c.identites[0].identifiant == "1001"); #expect(c.complets)
    }
    @Test func leMotDePasseResteEntier() {
        #expect(Codes(texte: "Password : -a*b'-\nUser : 1").motDePasse == "-a*b'-")
    }
    @Test func ilManqueQuelqueChose() {
        #expect(Codes(texte: "bonjour").manque.count == 3)
        #expect(Codes(texte: "Identifiant : 1001\nServeur : sip.example.com").manque == ["le mot de passe"])
    }
    @Test func dUnIPhoneALAutre() {
        var l = Ligne(nom: "Bureau", numero: "0199005206", utilisateur: "1001", identifiant: "1001", domaine: "sip.example.com", serveurs: ["a.example.com:5062"])
        l.reglages.transport = .udp
        let c = Codes(texte: Partage.texte(l, motDePasse: "é\"x"))
        #expect(c.nom == "Bureau"); #expect(c.motDePasse == "é\"x"); #expect(c.serveurs == ["a.example.com:5062"]); #expect(c.transport == .udp)
    }
}

@Suite struct LesNumeros {
    @Test func formats() {
        #expect(Numeros.compose("06 39 98 41 07", format: .plus) == "+33639984107")
        #expect(Numeros.compose("06 39 98 41 07", format: .zeros) == "0033639984107")
        #expect(Numeros.compose("06 39 98 41 07", format: .nu) == "33639984107")
        #expect(Numeros.compose("+33 6 39 98 41 07", format: .national) == "0639984107")
        #expect(Numeros.compose("+32 2 123 45 67", format: .national) == "003221234567")
        #expect(Numeros.compose("06 39 98 41 07", format: .automatique) == "0639984107")
        #expect(Numeros.compose("0639984107", format: .national, sortie: "0") == "00639984107")
    }
    @Test(arguments: ["204", "3900", "118218", "*97", "*21*0639984107#", "#31#", "15"]) func lesPostesEtLesCodesRestentTelsQuels(_ n: String) {
        #expect(Numeros.compose(n, format: .plus, sortie: "0") == n); #expect(Numeros.autresFormats(n).isEmpty)
    }
    @Test func memeNumero() {
        #expect(Set(["06 39 98 41 07", "+33639984107", "0033 6 39 98 41 07", "33639984107"].map { Numeros.cle($0) }).count == 1)
        #expect(Numeros.cle("204") != Numeros.cle("1204"))
    }
    @Test func affichage() {
        #expect(Numeros.joli("+33639984107") == "06 39 98 41 07"); #expect(Numeros.joli("204") == "204"); #expect(Numeros.joli("bob12") == "bob12"); #expect(Numeros.compose("bob12", format: .plus) == "bob12")
        #expect(Numeros.enTapant("0639") == "06 39"); #expect(Numeros.enTapant("+33639") == "+33 6 39"); #expect(Numeros.enTapant("3900") == "3900")
    }
    @Test func demarchage() {
        #expect(Numeros.estDuDemarchage("+33162000000")); #expect(Numeros.estDuDemarchage("0948123456")); #expect(!Numeros.estDuDemarchage("0639984107")); #expect(!Numeros.estDuDemarchage("162"))
    }
    @Test func adresses() {
        let a = AdresseSIP("\"Nadia F.\" <sip:+33639984107@sip.example.com;user=phone>;tag=1")
        #expect(a.nom == "Nadia F."); #expect(a.utilisateur == "+33639984107"); #expect(a.domaine == "sip.example.com")
        #expect(AdresseSIP("sip:anonymous@anonymous.invalid").utilisateur == "anonymous"); #expect(AdresseSIP("<tel:+33199002740>").utilisateur == "+33199002740")
        #expect(AdresseSIP.echappe("*21*06#") == "*21*06%23")
    }
    @Test func autresFormats() { #expect(Numeros.autresFormats("0639984107") == [.plus, .zeros, .nu]); #expect(Numeros.autresFormats("+33639984107") == [.national, .zeros, .nu]) }
}

@Suite struct LeCarnet {
    let gens = [Personne(id: "1", nom: "Nadia Ferhat", numeros: [Numero("Mobile", "+33 6 39 98 41 07")]), Personne(id: "2", nom: "Maman", numeros: [Numero("Fixe", "04 65 71 20 36"), Numero("Mobile", "06 39 98 12 70")]), Personne(id: "3", nom: "Inès Caron", numeros: [Numero("Poste", "226")])]
    @Test func parTouches() {
        #expect(Recherche.parTouches("62", gens).map(\.personne.nom) == ["Nadia Ferhat", "Maman"])
        #expect(Recherche.parTouches("63", gens).isEmpty)
        #expect(Recherche.parTouches("337", gens).map(\.personne.nom) == ["Nadia Ferhat"])
        #expect(Recherche.parTouches("337", gens)[0].lettres == 6..<9)
        #expect(Recherche.parTouches("063998", gens).map(\.id) == ["1", "2"])
        #expect(Recherche.parTouches("+3363998", gens).map(\.id) == ["1", "2"])
        #expect(Recherche.parTouches("22", gens).map(\.id) == ["3"])
        #expect(Recherche.parTouches("*97", gens).isEmpty)
    }
    @Test func accents() { #expect(Recherche.trouve("ines", dans: "Inès Caron") == 0..<4); #expect(Recherche.trouve("CAR", dans: "Inès Caron") == 5..<8); #expect(Recherche.trouve("", dans: "x") == nil); #expect(Recherche.trouve("long", dans: "x") == nil) }
    @Test func historique() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Paris")!
        let m = c.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 15))!
        func a(_ n: String, _ s: Sens, _ h: Double) -> Appel { Appel(numero: n, sens: s, date: m.addingTimeInterval(-h * 3600), ligne: nil) }
        let j = Historique.jours([a("0639981270", .manque, 1), a("+33639981270", .manque, 2), a("0639981270", .entrant, 3), a("204", .manque, 20), a("204", .manque, 70), a("204", .manque, 24 * 40)], maintenant: m, calendrier: c)
        #expect(j.map(\.titre) == ["Aujourd’hui", "Hier", "Cette semaine", "Plus ancien"]); #expect(j[0].groupes.map(\.appels.count) == [2, 1])
    }
    @Test func horaires() {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Paris")!
        func d(_ j: Int, _ h: Int) -> Date { c.date(from: DateComponents(year: 2026, month: 12, day: j, hour: h))! }
        var h = Horaires(); #expect(h.ouvert(d(31, 10), c)); #expect(!h.ouvert(d(31, 18), c)); #expect(!h.ouvert(d(27, 10), c)); #expect(h.texte == "Lundi au vendredi, 9 h à 18 h")
        h.debut = 20 * 60; h.fin = 6 * 60; h.jours = [5]; #expect(h.ouvert(d(31, 22), c)); #expect(!h.ouvert(d(31, 3), c))
    }
    @Test func messagerie() {
        #expect(Messagerie.nouveaux("Messages-Waiting: yes\r\nMessage-Account: sip:*97@x.test\r\nVoice-Message: 2/8 (0/0)\r\n") == 2)
        #expect(Messagerie.compte("Messages-Waiting: yes\r\nMessage-Account: sip:*97@x.test\r\n") == "*97")
        #expect(Messagerie.nouveaux("Messages-Waiting: no\r\n") == 0); #expect(Messagerie.nouveaux("Messages-Waiting: yes\r\n") == 1)
    }
    @Test func rapportSansSecret() {
        let r = Rapport.masque("Authorization: Digest username=\"x\"\nFrom: <sip:+33639984107@a>\nmot EXEMPLE123", secrets: ["EXEMPLE123"])
        #expect(!r.contains("Digest")); #expect(!r.contains("39984107")); #expect(!r.contains("EXEMPLE")); #expect(r.contains("•••07"))
    }
}

@Suite struct LesChemins {
    @Test func adresseInterne() {
        for (h, s) in [("pcgw-1.interne.test", "203.0.113.5"), ("10.1.2.3", "203.0.113.5"), ("100.70.0.1", "203.0.113.5"), ("[fd00::1]", "2001:db8::1")] { #expect(Chemins.adresseInterne(h, source: s), "\(h)") }
        for (h, s) in [("203.0.113.5", "203.0.113.5"), ("203.0.113.9", "203.0.113.5"), ("192.168.1.9", "192.168.1.2"), ("127.0.0.1", "127.0.0.1"), ("[2001:db8::2]", "2001:db8::1")] { #expect(!Chemins.adresseInterne(h, source: s), "\(h)") }
    }
    @Test func adresseVueDInternet() {
        var r = Reglages()
        #expect(Chemins.passage(r, surPlace: false).count == 2); #expect(Chemins.passage(r, surPlace: true).isEmpty)
        r.passage = .stun; #expect(Chemins.passage(r, surPlace: true).count == 2)
        r.serveurPassage = " stun.test:3478 "; #expect(Chemins.passage(r, surPlace: false) == ["stun.test:3478"])
        r.passage = .rien; #expect(Chemins.passage(r, surPlace: false).isEmpty)
    }
    @Test func unDelaiParServeur() {
        #expect(Chemins.serveurs(Chemins.entrees(serveurs: ["un.test:5062", "deux.test:5062"], domaine: "", transport: nil)).map(\.nom) == ["un.test", "deux.test"])
        #expect(Chemins.serveurs(Chemins.entrees(serveurs: ["un.test:5060", "un.test:5070"], domaine: "", transport: nil)).map(\.nom) == ["un.test:5060", "un.test:5070"])
        var s = DelaiServeur(nom: "un.test"); s.note(38.4); s.note(51); #expect(s.delai == 38)
        #expect(s.est(Chemin(hote: "un.test", port: 5062, transport: .udp, v6: true))); #expect(!s.est(Chemin(hote: "deux.test", port: 5062, transport: .udp, v6: false))); #expect(!s.est(nil))
    }
    @Test func entrees() {
        #expect(Chemins.entrees(serveurs: [], domaine: "sip.example.com", transport: nil).map(\.port) == [5061, 5060, 5060])
        #expect(Chemins.entrees(serveurs: ["a.test:5062"], domaine: "x", transport: .udp) == [Entree(hote: "a.test", port: 5062, transport: .udp)])
        let s = Chemins.separe("[2001:db8::1]:5062"); #expect(s.0 == "2001:db8::1"); #expect(s.1 == 5062)
    }
    @Test func leMeilleur() {
        func c(_ h: String, _ t: Transport, _ d: Double) -> (chemin: Chemin, delai: Double) { (Chemin(hote: h, port: 1, transport: t, v6: false), d) }
        #expect(Chemins.range([c("lent", .udp, 90), c("tcp", .tcp, 2), c("vite", .udp, 9), c("sur", .tls, 200)]).map(\.chemin.hote) == ["sur", "vite", "lent", "tcp"])
    }
    @Test func pourquoi() { #expect(Echec(code: 486) == .occupe); #expect(Echec(code: 404) == .inexistant); #expect(Echec(code: 503) == .panne); #expect(Echec(code: 403) == .refus) }
    @Test func sons() { let d = Sons.retour; #expect(d.count == 44 + 16000 * 5 * 2); #expect(d.prefix(4) == Data("RIFF".utf8)); #expect(Sons.touche("A") == nil) }
}
