import Coeur
import SwiftUI

struct Racine: View {
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Navigation.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        @Bindable var tel = tel
        Group {
            if donnees.lignes.isEmpty || (tel.enInstallation && !nav.connexion) { Connexion(premiere: true) } else {
                TabView(selection: $nav.onglet) {
                    Tab("Appels", systemImage: "phone.fill", value: Onglet.appels) { pile(.appels) { Appels() } }.badge(donnees.appels.count { !$0.vu })
                    Tab("Contacts", systemImage: "person.fill", value: Onglet.contacts) { pile(.contacts) { Contacts() } }
                    Tab("Clavier", systemImage: "circle.grid.3x3.fill", value: Onglet.clavier) { pile(.clavier) { Clavier() } }
                    Tab("Recherche", systemImage: "magnifyingglass", value: Onglet.recherche) { pile(.recherche) { Chercher() } }
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                .modifier(Reduit(actif: !tel.appels.isEmpty && !tel.deplie))
                .sheet(isPresented: $nav.connexion) { Connexion(premiere: false) }
            }
        }
        .fullScreenCover(isPresented: $tel.deplie) { EcranAppel().environment(tel).environment(donnees).environment(tel.carnet) }
        .alert("Le micro est coupé", isPresented: $tel.microRefuse) {
            Button("Ouvrir Réglages") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            Button("Plus tard", role: .cancel) {}
        } message: { Text("Sans micro, personne ne t’entend. Autorise-le pour appeler.") }
    }
    private func pile(_ o: Onglet, @ViewBuilder _ v: () -> some View) -> some View {
        NavigationStack(path: nav.chemin(o)) {
            v().navigationDestination(for: Page.self) { p in
                switch p {
                case let .fiche(n): Fiche(numero: n)
                case .lignes: MesLignes()
                case let .ligne(i): PageLigne(id: i)
                case let .avance(i): Avance(id: i)
                case let .renvois(i): Renvois(id: i)
                case let .codes(i): PageCodes(id: i)
                case .reglages: PageReglages()
                case .bloques: Bloques()
                case .diagnostic: Diagnostic()
                }
            }
        }
    }
}

/// L’appel continue en petit, au-dessus des onglets.
private struct Reduit: ViewModifier {
    let actif: Bool
    @Environment(Telephone.self) private var tel
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) { content.tabViewBottomAccessory(isEnabled: actif) { barre } } else if actif { content.tabViewBottomAccessory { barre } } else { content }
    }
    @ViewBuilder private var barre: some View {
        if let a = tel.actuel {
            HStack(spacing: 10) {
                Image(systemName: "phone.fill").foregroundStyle(.green)
                Text(a.nom).fontWeight(.semibold).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { t in Text(a.depuis == nil ? "Appel…" : Duree.montre(a.duree(t.date))).monospacedDigit().foregroundStyle(.secondary) }
                Spacer()
                Button("Raccrocher", systemImage: "phone.down.fill") { tel.raccroche(a) }.labelStyle(.iconOnly).foregroundStyle(.red)
            }
            .padding(.horizontal, 16).contentShape(.rect).onTapGesture { tel.deplie = true }.accessibilityIdentifier("appel-reduit")
        }
    }
}
