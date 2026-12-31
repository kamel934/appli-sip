import AVFoundation
import Coeur
import SwiftUI

/// Une personne, ou un numéro inconnu : ses numéros, ses appels et ce que j’ai noté.
struct Fiche: View {
    let numero: String
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @State private var note = ""
    @State private var modifie = false
    @State private var rappel = false
    @State private var refus = false
    @State private var lecteur: AVAudioPlayer?
    @State private var lu: String?
    @FocusState private var ecrit: Bool

    private var personne: Personne? { carnet.qui(numero) }
    private var numeros: [Numero] { personne?.numeros ?? [Numero("Numéro", numero)] }
    private var cles: Set<String> { Set(numeros.map { donnees.cle($0.valeur) }) }
    private var nom: String { carnet.nom(numero, sinon: donnees.appels.first { donnees.cle($0.numero) == donnees.cle(numero) }?.nom ?? "", pays: donnees.pays) }
    private enum Fait: Identifiable { case appel(Appel), note(Note); var id: UUID { switch self { case let .appel(a): a.id; case let .note(n): n.id } }; var date: Date { switch self { case let .appel(a): a.date; case let .note(n): n.date } } }
    private var faits: [Fait] { (donnees.appels.filter { cles.contains(donnees.cle($0.numero)) }.map(Fait.appel) + donnees.notes.filter { cles.contains($0.cle) }.map(Fait.note)).sorted { $0.date > $1.date } }

    var body: some View {
        let favori = donnees.favoris.contains { cles.contains(donnees.cle($0.numero)) }, quandRappel = cles.compactMap { donnees.rappels[$0] }.min(), bloque = donnees.estBloque(numero)
        List {
            Section {
                VStack(spacing: 4) {
                    Pastille(nom: nom, personne: personne, numero: numero, taille: 96).padding(.bottom, 6)
                    Text(nom).font(.title.bold()).multilineTextAlignment(.center)
                    if let d = personne?.detail, !d.isEmpty { Text(d).foregroundStyle(.secondary) }
                    if bloque { Label("Numéro bloqué", systemImage: "hand.raised.fill").font(.subheadline).foregroundStyle(.red) }
                    HStack(spacing: 10) {
                        action("Appeler", "phone.fill", plein: true) { tel.appelle(numeros[0].valeur == numero ? numero : numeros[0].valeur, nom: nom) }
                        action("Rappel", quandRappel == nil ? "bell" : "bell.fill") { rappel = true }
                        action("Favori", favori ? "star.fill" : "star") { if favori { donnees.favoris.removeAll { cles.contains(donnees.cle($0.numero)) } } else { donnees.favoris.append(Favori(numero: numeros[0].valeur, nom: nom)) } }
                    }.padding(.top, 12)
                }.frame(maxWidth: .infinity)
            }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
            Section {
                ForEach(numeros, id: \.self) { n in
                    Button { tel.appelle(n.valeur, nom: nom) } label: { HStack { Text(n.type); Spacer(); Text(Numeros.joli(n.valeur, pays: donnees.pays)).fontWeight(.medium).monospacedDigit(); Image(systemName: "phone.fill").foregroundStyle(.tint) } }.tint(.primary)
                        .contextMenu { Button("Copier", systemImage: "doc.on.doc") { UIPasteboard.general.string = n.valeur } }
                }
                if donnees.lignes.count > 1 {
                    Picker("Appeler depuis", selection: Binding { donnees.depuis[donnees.cle(numeros[0].valeur)] } set: { v in for k in cles { donnees.depuis[k] = v } }) { Text("Automatique").tag(UUID?.none); ForEach(donnees.lignes) { Text($0.nom).tag(UUID?.some($0.id)) } }
                }
                if let r = quandRappel { HStack { Text("Rappel"); Spacer(); Text(r.formatted(.dateTime.weekday(.wide).day().month().hour().minute())).foregroundStyle(.secondary) }.swipeActions { Button("Annuler", role: .destructive) { Task { for n in numeros { _ = await tel.rappelle(n.valeur, nom: nom, quand: nil) } } } } }
            }
            if !faits.isEmpty { Section("Appels et notes") { ForEach(faits) { rang($0) } } }
        }
        .listSectionSpacing(.compact)
        .scrollContentBackground(.hidden)
        .background { ZStack(alignment: .top) { Color(.systemGroupedBackground); LinearGradient(colors: [(personne.map { Teinte.pour($0.nom) } ?? .ardoise).haut.opacity(0.42), .clear], startPoint: .top, endPoint: .bottom).frame(height: 360) }.ignoresSafeArea() }
        .safeAreaBar(edge: .bottom) {
            HStack(spacing: 10) {
                TextField("Écrire une note", text: $note, axis: .vertical).lineLimit(1...4).focused($ecrit).padding(.horizontal, 18).padding(.vertical, 13).glassEffect(.regular.interactive(), in: .rect(cornerRadius: 24)).accessibilityIdentifier("note")
                if !note.isEmpty { Button("Garder la note", systemImage: "arrow.up") { donnees.notes.insert(Note(cle: donnees.cle(numero), texte: note.trimmingCharacters(in: .whitespacesAndNewlines)), at: 0); note = ""; ecrit = false }.labelStyle(.iconOnly).font(.title3.bold()).buttonStyle(.glassProminent).buttonBorderShape(.circle).controlSize(.large) }
            }.padding(.horizontal, 16).padding(.bottom, 8)
        }
        .navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
        .toolbar {
            Menu("Plus", systemImage: "ellipsis") {
                Button(personne == nil ? "Ajouter aux contacts" : "Modifier", systemImage: personne == nil ? "person.badge.plus" : "pencil") { modifie = true }
                Button("Appeler en numéro masqué", systemImage: "eye.slash") { tel.appelle(numeros[0].valeur, nom: nom, masque: true) }
                ShareLink("Partager", item: "\(nom)\n" + numeros.map { Numeros.joli($0.valeur, pays: donnees.pays) }.joined(separator: "\n"))
                Button(bloque ? "Débloquer" : "Bloquer", systemImage: "hand.raised", role: bloque ? nil : .destructive) { for n in numeros { donnees.bloque(n.valeur, !bloque) } }
            }
        }
        .sheet(isPresented: $modifie) { EditeContact(personne: personne, numero: personne?.numeros.first?.valeur ?? numero) }
        .sheet(isPresented: $rappel) { ChoixRappel { d in Task { if await !tel.rappelle(numeros[0].valeur, nom: nom, quand: d) { refus = true } } } }
        .alert("Rappel impossible", isPresented: $refus) {} message: { Text("Autorise les notifications dans Réglages, puis recommence.") }
        .onDisappear { lecteur?.stop() }
    }
    private func action(_ t: String, _ i: String, plein: Bool = false, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { VStack(spacing: 4) { Image(systemName: i).font(.system(size: 19, weight: .semibold)); Text(t).font(.footnote).fontWeight(.semibold) }.frame(maxWidth: .infinity).frame(height: 58).foregroundStyle(plein ? AnyShapeStyle(.white) : AnyShapeStyle(.tint)).contentShape(.rect) }
            .buttonStyle(.plain).glassEffect(plein ? .regular.tint(.vertAppel).interactive() : .regular.interactive(), in: .rect(cornerRadius: 20)).accessibilityIdentifier("fiche-\(t)")
    }
    @ViewBuilder private func rang(_ f: Fait) -> some View {
        switch f {
        case let .note(n):
            HStack(spacing: 12) { rond("square.and.pencil", .orange); Text(n.texte); Spacer(minLength: 0) }
                .swipeActions { Button("Effacer", systemImage: "trash", role: .destructive) { donnees.notes.removeAll { $0.id == n.id } } }
        case let .appel(a):
            HStack(spacing: 12) {
                rond(RangAppel.image(a), a.sens == .manque ? .red : .gray)
                VStack(alignment: .leading) { Text(a.sens == .manque ? "Appel manqué" : a.sens == .refuse ? "Appel refusé" : a.sens == .entrant ? "Appel reçu, \(a.resume)" : a.duree > 0 ? "Tu as appelé, \(a.resume)" : "Tu as appelé, \(a.resume.lowercased())"); if a.sortEchoue { Text(a.echec!.conseil).font(.footnote).foregroundStyle(.secondary) } }
                Spacer(minLength: 4)
                if let e = a.enregistrement { Button(lu == e ? "Arrêter" : "Écouter", systemImage: lu == e ? "stop.circle.fill" : "play.circle.fill") { ecoute(e) }.labelStyle(.iconOnly).font(.title2).buttonStyle(.borderless); ShareLink(item: Donnees.enregistrements.appendingPathComponent(e)).labelStyle(.iconOnly).buttonStyle(.borderless) }
                Text(quand(a.date)).font(.subheadline).foregroundStyle(.secondary)
            }.swipeActions { Button("Effacer", systemImage: "trash", role: .destructive) { a.oublieLaBande(); donnees.appels.removeAll { $0.id == a.id } } }
        }
    }
    private func rond(_ i: String, _ c: Color) -> some View { Image(systemName: i).font(.system(size: 13, weight: .semibold)).foregroundStyle(c).frame(width: 30, height: 30).background(c.opacity(0.16), in: .circle) }
    private func ecoute(_ e: String) {
        lecteur?.stop()
        if lu == e { lu = nil; return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        lecteur = try? AVAudioPlayer(contentsOf: Donnees.enregistrements.appendingPathComponent(e)); lecteur?.play(); lu = lecteur == nil ? nil : e
    }
}
private extension Appel { var sortEchoue: Bool { sens == .sortant && echec != nil } }

struct ChoixRappel: View {
    let choisis: (Date) -> Void
    @State private var date = Date.now.addingTimeInterval(3600)
    @Environment(\.dismiss) private var ferme
    static var rapides: [(String, Date)] {
        let c = Calendar.current, n = Date.now
        func a(_ h: Int, _ j: Int) -> Date { c.date(bySettingHour: h, minute: 0, second: 0, of: c.date(byAdding: .day, value: j, to: n)!)! }
        let lundi = c.nextDate(after: n, matching: DateComponents(hour: 9, weekday: 2), matchingPolicy: .nextTime) ?? a(9, 7)
        return (c.component(.hour, from: n) < 18 ? [("Ce soir", a(19, 0))] : []) + [("Demain", a(9, 1)), ("Lundi", lundi)]
    }
    var body: some View {
        NavigationStack {
            Form {
                Section { ForEach(Self.rapides, id: \.0) { r in Button { choisis(r.1); ferme() } label: { HStack { Text(r.0); Spacer(); Text(r.1.formatted(.dateTime.weekday(.wide).hour().minute())).foregroundStyle(.secondary) } }.tint(.primary) } }
                Section { DatePicker("Choisir", selection: $date, in: Date.now...); Button("Me le rappeler à cette date") { choisis(date); ferme() } }
            }.navigationTitle("Me le rappeler").navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark") { ferme() } } }
        }.presentationDetents([.medium])
    }
}
