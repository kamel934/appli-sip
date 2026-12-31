import Coeur
import SwiftUI

struct Appels: View {
    enum Filtre: String, CaseIterable { case tous = "Tous", manques = "Manqués", messages = "Messages" }
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @Environment(Navigation.self) private var nav
    @State private var filtre = Filtre.tous
    @State private var ligne: UUID?
    @State private var toutEffacer = false

    private var liste: [Appel] { donnees.appels.filter { (filtre != .manques || $0.sens == .manque) && (ligne == nil || $0.ligne == ligne) } }

    var body: some View {
        List {
            if !tel.reseau.ouvert { alerte("wifi.slash", "Pas d’internet", "Tes lignes reviennent dès que ça repart.") { nav.va(.diagnostic) } } else {
                ForEach(tel.enPanne) { l in alerte("exclamationmark.triangle.fill", tel.etat(l.id) == .refusee ? "\(l.nom) : codes refusés" : tel.etat(l.id) == .barree ? "\(l.nom) : refusée sur ce réseau" : "\(l.nom) ne répond pas", "Touche pour voir et réparer.") { nav.va(.ligne(l.id)) } }
            }
            Section {
                if donnees.prefs.favorisVisibles, !donnees.favoris.isEmpty { favoris }
                HStack {
                    Picker("Filtre", selection: $filtre) { ForEach(Filtre.allCases, id: \.self) { f in Text(titre(f)).tag(f) } }.pickerStyle(.segmented)
                    if donnees.lignes.count > 1 {
                        Menu { Picker("Lignes", selection: $ligne) { Text("Toutes les lignes").tag(UUID?.none); ForEach(donnees.lignes) { Text($0.nom).tag(UUID?.some($0.id)) } } } label: { Image(systemName: ligne == nil ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill").frame(width: 36, height: 32) }.accessibilityLabel("Choisir une ligne")
                    }
                }
            }.listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            if filtre == .messages { messages } else {
                ForEach(Historique.jours(liste, pays: donnees.pays)) { j in Section(j.titre) { ForEach(j.groupes) { g in RangAppel(groupe: g) } } }
            }
        }
        .listSectionSpacing(.compact).environment(\.defaultMinListRowHeight, 40)
        .overlay { if filtre != .messages, liste.isEmpty { ContentUnavailableView { Label(filtre == .manques ? "Aucun appel manqué" : "Aucun appel", systemImage: "phone") } description: { Text(filtre == .manques ? "Tout le monde a pu te joindre." : "Tes appels s’affichent ici.") } actions: { if filtre == .tous { Button("Composer un numéro") { nav.onglet = .clavier }.buttonStyle(.glassProminent) } } } }
        .navigationTitle("Appels")
        .toolbar {
            Menu("Plus", systemImage: "ellipsis") {
                Button("Mes lignes", systemImage: "phone") { nav.va(.lignes) }
                Button("Réglages", systemImage: "gearshape") { nav.va(.reglages) }
                Divider()
                Toggle("Afficher les favoris", systemImage: "star", isOn: Bindable(donnees).prefs.favorisVisibles)
                Button("Effacer les appels", systemImage: "trash", role: .destructive) { toutEffacer = true }.disabled(donnees.appels.isEmpty)
            }
        }
        .confirmationDialog("Effacer tous les appels ?", isPresented: $toutEffacer, titleVisibility: .visible) { Button("Tout effacer", role: .destructive) { for a in donnees.appels { a.oublieLaBande() }; donnees.appels = [] } } message: { Text("Les notes et les contacts restent. Les enregistrements partent aussi.") }
        .onDisappear(perform: vus)
        .onChange(of: nav.onglet) { vus() }
    }
    private func vus() { if donnees.appels.contains(where: { !$0.vu }) { donnees.appels = donnees.appels.map { var a = $0; a.vu = true; return a } } }
    private func titre(_ f: Filtre) -> String { let n = f == .manques ? donnees.appels.count { !$0.vu } : f == .messages ? tel.messages.values.reduce(0, +) : 0; return n > 0 ? "\(f.rawValue) \(n)" : f.rawValue }

    private func alerte(_ image: String, _ t: String, _ d: String, _ f: @escaping () -> Void) -> some View {
        Section { Button(action: f) { HStack(spacing: 12) { Image(systemName: image).foregroundStyle(.red).frame(width: 36, height: 36).background(.red.opacity(0.13), in: .circle); VStack(alignment: .leading) { Text(t).fontWeight(.semibold); Text(d).font(.footnote).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary) } }.tint(.primary) }
    }
    private var favoris: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 16) {
                ForEach(donnees.favoris) { f in
                    let p = carnet.qui(f.numero), nom = p?.nom ?? f.nom
                    Button { tel.appelle(f.numero, nom: nom) } label: { VStack(spacing: 5) { Pastille(nom: nom, personne: p, taille: 52); Text(p?.court ?? nom).font(.caption).fontWeight(.medium).lineLimit(1) }.frame(width: 62) }
                        .buttonStyle(.plain).accessibilityLabel("Appeler \(nom)")
                        .contextMenu { Button("Voir la fiche", systemImage: "person.crop.circle") { nav.va(.fiche(f.numero)) }; Button("Enlever des favoris", systemImage: "star.slash", role: .destructive) { donnees.favoris.removeAll { $0 == f } } }
                }
            }.padding(.horizontal, 4)
        }.scrollIndicators(.hidden).scrollClipDisabled()
    }
    @ViewBuilder private var messages: some View {
        Section {
            ForEach(donnees.lignes) { l in
                let n = tel.messages[l.id] ?? 0
                Button { if l.messagerie.isEmpty { nav.va(.ligne(l.id)) } else { tel.appelle(l.messagerie, nom: "Messagerie", ligne: l.id) } } label: {
                    HStack(spacing: 12) { Pastille(ligne: l); VStack(alignment: .leading) { Text(l.nom).fontWeight(.semibold); Text(n == 0 ? "Aucun nouveau message" : n == 1 ? "1 nouveau message" : "\(n) nouveaux messages").font(.footnote).foregroundStyle(n > 0 ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)) }; Spacer(); Text(l.messagerie.isEmpty ? "Régler" : "Écouter").foregroundStyle(.tint) }
                }.tint(.primary)
            }
        } footer: { Text("Les messages restent chez ton opérateur : l’appli l’appelle pour les écouter.") }
    }
}

extension Appel { func oublieLaBande() { if let e = enregistrement { try? FileManager.default.removeItem(at: Donnees.enregistrements.appendingPathComponent(e)) } } }

struct RangAppel: View {
    let groupe: Historique.Groupe
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @Environment(Navigation.self) private var nav
    var body: some View {
        let a = groupe.dernier, p = carnet.qui(a.numero), nom = carnet.nom(a.numero, sinon: a.nom, pays: donnees.pays), l = donnees.ligne(a.ligne), masque = Numeros.estMasque(a.numero)
        HStack(spacing: 12) {
            Button { if !masque { nav.va(.fiche(a.numero)) } } label: {
                HStack(spacing: 12) {
                    Pastille(nom: nom, personne: p, numero: a.numero, refuse: a.sens == .refuse)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(nom + (groupe.appels.count > 1 ? " (\(groupe.appels.count))" : "")).fontWeight(.semibold).foregroundStyle(a.sens == .manque ? .red : .primary).lineLimit(1)
                        HStack(spacing: 10) {
                            Label(a.resume, systemImage: Self.image(a)); if let l, donnees.lignes.count > 1 { Label(l.nom, systemImage: l.icone.rawValue) }
                            if a.enregistrement != nil { Image(systemName: "waveform").accessibilityLabel("Enregistré") }
                        }.labelStyle(Serre()).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(quand(a.date)).font(.subheadline).foregroundStyle(.secondary)
                }.contentShape(.rect)
            }.buttonStyle(.plain)
            Button("Appeler \(nom)", systemImage: "phone.fill") { tel.appelle(a.numero, nom: nom, ligne: a.ligne) }.labelStyle(.iconOnly).buttonStyle(.borderless).disabled(masque)
        }
        .swipeActions(edge: .trailing) { Button("Effacer", systemImage: "trash", role: .destructive) { let ids = Set(groupe.appels.map(\.id)); groupe.appels.forEach { $0.oublieLaBande() }; donnees.appels.removeAll { ids.contains($0.id) } } }
        .swipeActions(edge: .leading) { if !masque { Button("Bloquer", systemImage: "hand.raised.fill") { donnees.bloque(a.numero, !donnees.estBloque(a.numero)) }.tint(.gray) } }
        .contextMenu { if !masque { Button("Copier le numéro", systemImage: "doc.on.doc") { UIPasteboard.general.string = a.numero }; Button("Modifier avant d’appeler", systemImage: "circle.grid.3x3") { nav.tape = a.numero; nav.onglet = .clavier } } }
    }
    static func image(_ a: Appel) -> String { switch a.sens { case .entrant: "phone.arrow.down.left"; case .sortant: "phone.arrow.up.right"; case .manque: "phone.down"; case .refuse: "nosign" } }
}
struct Serre: LabelStyle { func makeBody(configuration c: Configuration) -> some View { HStack(spacing: 4) { c.icon.imageScale(.small); c.title } } }
