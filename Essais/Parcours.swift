import Network
import XCTest

/// L’appli entière, avec le faux opérateur de `faux-operateur/` à côté. Aucun vrai compte, aucun vrai numéro.
final class Parcours: XCTestCase {
    private var app = XCUIApplication()
    override func setUp() { continueAfterFailure = false }

    private func ouvre() {
        app.launchEnvironment = ["DEMO": "sip", "SANS_SYSTEME": "1"]
        app.launch()
    }
    private func vois(_ e: XCUIElement, _ s: Double = 10, _ quoi: String = "", ligne: UInt = #line) { XCTAssertTrue(e.waitForExistence(timeout: s), "Introuvable : \(quoi.isEmpty ? e.description : quoi)\n\(app.debugDescription.prefix(6000))", line: ligne) }
    private func dit(_ t: String, _ s: Double = 10, ligne: UInt = #line) { vois(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", t)).firstMatch, s, t, ligne: ligne) }
    private func photo(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }

    private func commande(_ c: String) -> String {
        let k = NWConnection(host: "127.0.0.1", port: 5080, using: .tcp), fini = expectation(description: c)
        nonisolated(unsafe) var tout = Data()
        func lis() { k.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { d, _, f, e in if let d { tout.append(d) }; if f || e != nil { fini.fulfill() } else { lis() } } }
        k.start(queue: .global()); k.send(content: Data("GET /\(c) HTTP/1.0\r\nHost: x\r\n\r\n".utf8), completion: .contentProcessed { _ in }); lis()
        wait(for: [fini], timeout: 30); k.cancel()
        return String(decoding: tout, as: UTF8.self)
    }
    private func journal(_ t: String, ligne: UInt = #line) { for _ in 0..<40 { if commande("journal").contains(t) { return }; usleep(150_000) }; XCTFail("Le faux opérateur n’a jamais vu « \(t) »\n\(commande("journal"))", line: ligne) }

    /// Sur une machine lente, le clavier arrive après le toucher.
    private func ecris(_ e: XCUIElement, _ t: String) {
        e.tap()
        for _ in 0..<6 where e.value(forKey: "hasKeyboardFocus") as? Bool != true { sleep(2); if e.value(forKey: "hasKeyboardFocus") as? Bool != true { e.tap() } }
        e.typeText(t)
    }
    private func connecte(_ mdp: String = "secret1", serveur: String = "127.0.0.1:5070") {
        vois(app.buttons["a-la-main"]); app.buttons["a-la-main"].tap()
        vois(app.textFields["identifiant"]); ecris(app.textFields["identifiant"], "1001")
        ecris(app.secureTextFields["mdp"], mdp)
        ecris(app.textFields["serveur"], serveur)
        app.buttons["continuer"].tap()
    }
    private func pret() { ouvre(); connecte(); dit("Ta ligne répond", 25); photo("ligne prête"); app.buttons["ouvrir"].tap(); vois(app.navigationBars["Appels"]) }
    private func compose(_ n: String) { app.tabBars.buttons["Clavier"].tap(); for c in n { app.buttons["touche-\(c)"].tap() }; app.buttons["appeler"].tap() }

    /// On descend dans le répertoire : les boutons du bas restent là.
    func testBarreDuBas() {
        app.launchEnvironment = ["DEMO": "normal", "PAGE": "contacts", "SANS_SYSTEME": "1"]; app.launch()
        vois(app.tabBars.buttons["Contacts"], 20)
        let avant = app.tabBars.firstMatch.frame.width
        app.swipeUp(); app.swipeUp(); sleep(1); photo("répertoire descendu")
        for b in ["Appels", "Contacts", "Clavier"] { XCTAssertTrue(app.tabBars.buttons[b].isHittable, b) }
        XCTAssertEqual(app.tabBars.firstMatch.frame.width, avant, accuracy: 2)
        app.tabBars.buttons["Clavier"].tap(); vois(app.buttons["touche-5"])
    }
    func testCodesRefuses() { ouvre(); connecte("faux"); dit("Codes refusés", 25); photo("codes refusés") }

    func testAppeler() {
        pret(); compose("0639984107")
        vois(app.staticTexts["appel-nom"]); XCTAssertEqual(app.staticTexts["appel-nom"].label, "Nadia Ferhat")
        dit("0:0", 12); photo("en appel")
        app.buttons["appel-Attente"].tap(); dit("En attente"); journal("\"attente\""); app.buttons["appel-Attente"].tap(); journal("\"reprise\"")
        app.buttons["appel-Clavier"].tap(); app.buttons["appel-touche-5"].tap(); journal("\"touche\":\"5\""); app.buttons["Masquer le clavier"].tap()
        app.buttons["noter"].tap(); let t = app.textViews["note-appel"].exists ? app.textViews["note-appel"] : app.textFields["note-appel"]; vois(t); t.typeText("Rendez-vous mardi"); photo("note en appel"); app.buttons["Fermer la note"].tap()
        app.buttons["reduire"].tap(); vois(app.otherElements["appel-reduit"].exists ? app.otherElements["appel-reduit"] : app.staticTexts["Nadia Ferhat"].firstMatch); photo("appel réduit"); app.staticTexts["Nadia Ferhat"].firstMatch.tap()
        vois(app.buttons["raccrocher"]); app.buttons["raccrocher"].tap(); journal("\"fin\"")
        app.tabBars.buttons["Appels"].tap(); vois(app.staticTexts["Nadia Ferhat"]); photo("dans la liste")
        app.staticTexts["Nadia Ferhat"].tap(); vois(app.staticTexts["Rendez-vous mardi"]); photo("fiche")
    }
    /// L’opérateur ne veut pas de cette connexion internet : ce ne sont pas les codes qu’il faut accuser.
    func testBarree() { ouvre(); connecte("secret1", serveur: "127.0.0.1:5072"); dit("Connexion refusée", 40); photo("connexion refusée") }

    /// Des codes tapés un par un, chez un opérateur dont le domaine n’est pas le serveur et dont le nom d’utilisateur n’est pas l’adresse.
    func testDomaine() {
        ouvre(); vois(app.buttons["a-la-main"]); app.buttons["a-la-main"].tap()
        func tape(_ c: String, _ t: String) { let e = app.textFields[c]; vois(e, 10, c); ecris(e, t) }
        tape("identifiant", "NDI0199005206.ABC.THD@operateur.test")
        ecris(app.secureTextFields["mdp"], "exemple123")
        tape("serveur", "127.0.0.1:5999, localhost:5072\n")
        app.buttons["avance"].tap(); tape("domaine", "ims.operateur.test\n"); tape("numero", "+33199005206\n"); photo("tapée à la main")
        app.buttons["continuer"].tap(); photo("recherche des serveurs"); dit("Ta ligne répond", 40); dit("Pas de réponse"); vois(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+ ms")).firstMatch, 5, "un délai"); photo("ligne à la main")
    }
    /// « Ça sonne » seulement quand le téléphone d’en face sonne vraiment.
    func testSonnerie() {
        pret(); compose("0199000008"); journal("en cours"); sleep(2); XCTAssertFalse(app.staticTexts["Ça sonne"].exists); photo("annonce de l’opérateur"); dit("Pas de réponse", 15); app.buttons["fermer"].tap()
        compose("0199000007"); journal("accusé"); dit("0:0", 15); journal("confirmé"); app.buttons["raccrocher"].tap(); journal("\"fin\"")
    }
    func testOccupe() { pret(); compose("0199000002"); dit("Occupé", 12); photo("occupé"); app.buttons["fermer"].tap(); app.tabBars.buttons["Appels"].tap(); dit("Occupé") }
    /// L’opérateur refuse 0199000006 et accepte +33199000006 : l’appli doit le trouver seule.
    func testFormatAppris() { pret(); compose("0199000006"); dit("0:0", 15); app.buttons["raccrocher"].tap() }
    func testRecevoir() {
        pret(); _ = commande("appelle?vers=1001&de=%2B33465712036&nom=")
        vois(app.buttons["repondre"], 12); XCTAssertEqual(app.staticTexts["appel-nom"].label, "Maman"); photo("appel reçu"); app.buttons["repondre"].tap(); journal("décroché"); dit("0:0")
        _ = commande("raccroche"); vois(app.navigationBars["Appels"])
        _ = commande("appelle?vers=1001&de=%2B33465712036&nom="); vois(app.buttons["refuser"], 12); app.buttons["refuser"].tap(); journal("\"code\":603")
        // Un numéro du démarchage ne sonne jamais.
        _ = commande("efface"); _ = commande("appelle?vers=1001&de=%2B33162014472&nom="); journal("\"code\":603"); XCTAssertFalse(app.buttons["repondre"].exists)
        dit("Refusé"); photo("après les appels reçus")
    }
}
