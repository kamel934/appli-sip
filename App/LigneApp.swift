import Coeur
import Intents
import SwiftUI
import UserNotifications

@main struct LigneApp: App {
    @UIApplicationDelegateAdaptor(Delegue.self) private var delegue
    @Environment(\.scenePhase) private var phase
    @State private var tel: Telephone = Demo.voulue.map { Demo.telephone($0) } ?? Telephone(donnees: Donnees(), carnet: Carnet(), reseau: Reseau())
    @State private var nav = Navigation()

    var body: some Scene {
        WindowGroup {
            Racine().environment(tel).environment(tel.donnees).environment(tel.carnet).environment(nav)
                .preferredColorScheme(tel.donnees.prefs.apparence == .auto ? nil : tel.donnees.prefs.apparence == .sombre ? .dark : .light)
                .task { delegue.ouvre = { nav.fiche($0) }; if let d = Demo.voulue { nav.lignesDemo = Dictionary(uniqueKeysWithValues: tel.donnees.lignes.enumerated().map { ($0.offset, $0.element.id) }); Demo.place(d, nav) }; await tel.carnet.lis(); await tel.demarre() }
                .onChange(of: tel.reseau.passage) { avant, _ in if avant > 0 { tel.reseauChange() } }
                .onChange(of: phase) { _, p in if p == .background { tel.passeDerriere() } else if p == .active { tel.passeDevant() } }
                // Un numéro touché dans une page : il s’affiche au clavier, on appelle soi-même.
                .onOpenURL { u in let a = AdresseSIP(u.absoluteString); if u.absoluteString.hasPrefix("lignesip:") { nav.codes = Codes(texte: u.absoluteString); nav.connexion = true } else if !a.utilisateur.isEmpty { nav.onglet = .clavier; nav.tape = a.utilisateur } }
                .onContinueUserActivity("INStartCallIntent") { a in if let n = (a.interaction?.intent as? INStartCallIntent)?.contacts?.first?.personHandle?.value { tel.appelle(n) } }
        }
    }
}

final class Delegue: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var ouvre: (String) -> Void = { _ in }
    func application(_ application: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool { UNUserNotificationCenter.current().delegate = self; return true }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard let n = r.notification.request.content.userInfo["numero"] as? String else { return }
        await MainActor.run { ouvre(n) }
    }
}

enum Onglet: Hashable { case appels, contacts, clavier, recherche }
enum Page: Hashable { case fiche(String), lignes, ligne(UUID), avance(UUID), renvois(UUID), codes(UUID), reglages, bloques, diagnostic }

@Observable final class Navigation {
    var onglet = Onglet.appels
    var chemins: [Onglet: [Page]] = [:]
    var tape = ""
    var recherche = ""
    var connexion = false
    var codes: Codes?
    @ObservationIgnored var lignesDemo: [Int: UUID] = [:]
    func va(_ p: Page) { chemins[onglet, default: []].append(p) }
    func fiche(_ numero: String) { onglet = .appels; chemins[.appels] = [.fiche(numero)] }
    func chemin(_ o: Onglet) -> Binding<[Page]> { Binding { self.chemins[o] ?? [] } set: { self.chemins[o] = $0 } }
}
