import Coeur
import SwiftUI

struct Contacts: View {
    @Environment(Carnet.self) private var carnet
    @State private var nouveau = false
    private var lettres: [(String, [Personne])] {
        Dictionary(grouping: carnet.gens) { p in p.nom.first.map { $0.isLetter ? Recherche.net(String($0)).uppercased() : "#" } ?? "#" }.sorted { ($0.key == "#" ? "ZZ" : $0.key) < ($1.key == "#" ? "ZZ" : $1.key) }.map { ($0.key, $0.value) }
    }
    var body: some View {
        List { ForEach(lettres, id: \.0) { l in Section { ForEach(l.1) { RangPersonne(personne: $0) } } header: { Text(l.0).padding(.vertical, -4) }.sectionIndexLabel(l.0) } }
            .listStyle(.plain).listSectionSpacing(0).environment(\.defaultMinListHeaderHeight, 0)
            .overlay {
                if !carnet.ouvert { ContentUnavailableView { Label("Tes contacts", systemImage: "person.crop.circle") } description: { Text("Pour voir les noms et appeler d’un toucher. Ils restent dans ton iPhone.") } actions: { Button("Afficher mes contacts") { if carnet.acces == .notDetermined { Task { await carnet.demande() } } else { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) } }.buttonStyle(.glassProminent) } } else if carnet.gens.isEmpty { ContentUnavailableView("Aucun contact", systemImage: "person", description: Text("Ajoute quelqu’un avec le bouton +.")) }
            }
            .navigationTitle("Contacts")
            .toolbar { Button("Ajouter", systemImage: "plus") { nouveau = true } }
            .sheet(isPresented: $nouveau) { EditeContact(personne: nil, numero: "") }
    }
}

struct RangPersonne: View {
    let personne: Personne
    var numero: Numero?
    var nom: Text?
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Navigation.self) private var nav
    var body: some View {
        let n = numero ?? personne.numeros[0]
        HStack(spacing: 12) {
            Button { nav.va(.fiche(n.valeur)) } label: {
                HStack(spacing: 12) { Pastille(nom: personne.nom, personne: personne); VStack(alignment: .leading, spacing: 1) { (nom ?? Text(personne.nom)).fontWeight(.semibold).lineLimit(1); Text("\(n.type) \(Numeros.joli(n.valeur, pays: donnees.pays))").font(.footnote).foregroundStyle(.secondary) }; Spacer(minLength: 4) }.contentShape(.rect)
            }.buttonStyle(.plain)
            Button("Appeler \(personne.nom)", systemImage: "phone.fill") { tel.appelle(n.valeur, nom: personne.nom) }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}

/// Un contact, nouveau ou à corriger.
struct EditeContact: View {
    let personne: Personne?
    @State var numero: String
    @State private var nom = ""
    @State private var rate = false
    @Environment(Carnet.self) private var carnet
    @Environment(\.dismiss) private var ferme
    var body: some View {
        NavigationStack {
            Form { TextField("Nom", text: $nom).textContentType(.name); TextField("Numéro", text: $numero).keyboardType(.phonePad) }
                .navigationTitle(personne == nil ? "Nouveau contact" : "Modifier").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark") { ferme() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", systemImage: "checkmark") { Task { if await carnet.enregistre(personne, nom: nom.trimmingCharacters(in: .whitespaces), numero: numero) { ferme() } else { rate = true } } }.disabled(nom.trimmingCharacters(in: .whitespaces).isEmpty || Numeros.net(numero).isEmpty) }
                }
                .alert("Contact non enregistré", isPresented: $rate) {} message: { Text("Autorise les contacts dans Réglages, puis recommence.") }
        }.onAppear { nom = personne?.nom ?? "" }.presentationDetents([.medium])
    }
}

struct Chercher: View {
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @Environment(Telephone.self) private var tel
    @Environment(Navigation.self) private var nav
    var body: some View {
        @Bindable var nav = nav
        let q = nav.recherche.trimmingCharacters(in: .whitespaces), chiffres = Numeros.net(q)
        let gens = carnet.gens.filter { p in Recherche.trouve(q, dans: p.nom) != nil || Recherche.trouve(q, dans: p.detail) != nil || (chiffres.count > 1 && p.numeros.contains { Numeros.net($0.valeur).contains(chiffres) || Numeros.cle($0.valeur).contains(chiffres) }) }
        let notes = donnees.notes.filter { Recherche.trouve(q, dans: $0.texte) != nil }
        let appels = Historique.jours(donnees.appels.filter { a in carnet.qui(a.numero) == nil && (Recherche.trouve(q, dans: a.nom) != nil || (chiffres.count > 1 && (a.numero.contains(chiffres) || Numeros.net(Numeros.joli(a.numero)).contains(chiffres)))) }).flatMap(\.groupes)
        List {
            if !q.isEmpty {
                if !gens.isEmpty { Section("Contacts") { ForEach(gens) { RangPersonne(personne: $0) } } }
                if !notes.isEmpty { Section("Notes") { ForEach(notes) { n in Button { nav.va(.fiche(n.cle)) } label: { VStack(alignment: .leading) { Text(n.texte); Text("\(carnet.nom(n.cle, pays: donnees.pays)), \(quand(n.date))").font(.footnote).foregroundStyle(.secondary) } }.tint(.primary) } } }
                if !appels.isEmpty { Section("Appels") { ForEach(appels.prefix(20)) { RangAppel(groupe: $0) } } }
                if gens.isEmpty, chiffres.count > 2 { Section { Button("Appeler \(Numeros.enTapant(chiffres))", systemImage: "phone.fill") { tel.appelle(chiffres) } } }
            }
        }
        .overlay { if q.isEmpty { ContentUnavailableView("Chercher", systemImage: "magnifyingglass", description: Text("Un nom, un numéro ou un mot de tes notes.")) } else if gens.isEmpty, notes.isEmpty, appels.isEmpty, chiffres.count < 3 { ContentUnavailableView.search(text: q) } }
        .navigationTitle("Recherche").searchable(text: $nav.recherche, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nom, numéro ou note")
    }
}
