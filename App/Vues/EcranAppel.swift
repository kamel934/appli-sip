import AVFoundation
import Coeur
import SwiftUI

struct EcranAppel: View {
    enum Feuille: String, Identifiable { case ajouter, transferer; var id: String { rawValue } }
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @State private var feuille: Feuille?
    @State private var clavier = false
    @State private var note = false
    @State private var tape = ""
    @State private var enregistrer = false
    @State private var rappelFait = false

    var body: some View {
        let a = tel.actuel, p = a.flatMap { carnet.qui($0.numero) }
        ZStack {
            FondAppel(teinte: p.map { Teinte.pour($0.nom) } ?? .ardoise)
            if let a {
                VStack(spacing: 0) {
                    barre(a)
                    if case let .fini(e) = a.phase { portrait(a, p); Spacer(); rate(a, e ?? .absent) } else if a.phase == .entrant { portrait(a, p); Spacer(); entrant(a) } else {
                        if clavier { Spacer(); Text(tape.isEmpty ? " " : tape).font(.largeTitle).monospacedDigit().lineLimit(1).truncationMode(.head).padding(.bottom, 12); Pave(clair: true) { c in tape.append(c); tel.touche(a, c) } } else if note { NoteEnAppel(a: a) { note = false }.padding(.top, 14) } else if let b = tel.autre { deux(a, b) } else { portrait(a, p) }
                        Spacer(minLength: 12)
                        if let i = tel.info { Text(i).font(.subheadline).fontWeight(.medium).padding(.bottom, 14).multilineTextAlignment(.center).task(id: i) { try? await Task.sleep(for: .seconds(4)); tel.info = nil } }
                        if !clavier { boutons(a) } else { Button("Masquer le clavier") { clavier = false }.fontWeight(.medium).padding(.bottom, 18) }
                        gros(tel.autre == nil ? "Raccrocher" : "Raccrocher avec \(a.nom)", "phone.down.fill", .rougeAppel) { tel.raccroche(a) }.accessibilityIdentifier("raccrocher")
                    }
                }.padding(.horizontal, 20).padding(.bottom, 12)
            }
        }
        .foregroundStyle(.white).environment(\.colorScheme, .dark).tint(.white)
        .sheet(item: $feuille) { f in ChoixPersonne(titre: f == .ajouter ? "Ajouter quelqu’un" : "Transférer l’appel", transfert: f == .transferer) { n, direct in guard let a else { return }; if f == .transferer, direct { tel.transfere(a, vers: n) } else { tel.appelle(n, ligne: a.ligne) } } }
        .confirmationDialog("Enregistrer cet appel ?", isPresented: $enregistrer, titleVisibility: .visible) { Button("Enregistrer") { if let a { Task { await tel.enregistre(a) } } } } message: { Text("Une voix prévient d’abord tout le monde. Si la personne n’est pas d’accord, arrête l’enregistrement : la loi le demande.") }
        .task { while !Task.isCancelled { await tel.releveQualite(); try? await Task.sleep(for: .seconds(3)) } }
        .onChange(of: a?.id) { clavier = false; note = false; tape = "" }
        .onAppear { UIDevice.current.isProximityMonitoringEnabled = true }.onDisappear { UIDevice.current.isProximityMonitoringEnabled = false }
        .statusBarHidden(false)
    }

    private func barre(_ a: EnCours) -> some View {
        HStack {
            if a.vivant, a.phase != .entrant { Button("Réduire", systemImage: "chevron.down") { tel.deplie = false }.labelStyle(.iconOnly).font(.headline).frame(width: 46, height: 46).glassEffect(.regular.interactive(), in: .circle).accessibilityIdentifier("reduire") }
            Spacer()
            if note || clavier { VStack { Text(a.nom).fontWeight(.semibold).lineLimit(1); duree(a).font(.footnote) }; Spacer() }
            if a.depuis != nil {
                Menu {
                    if let c = a.codec { Text(c.hd ? "Voix HD (\(c.rawValue))" : "Voix classique (\(c.rawValue))") }
                    Text(a.chiffree ? "Voix chiffrée" : "Voix non chiffrée")
                    if let q = tel.qualite { Text("Délai \(q.delai) ms, \(q.perte.formatted(.number.precision(.fractionLength(0...1)))) % perdu") }
                    Divider()
                    Button("Réduire le bruit autour", systemImage: "waveform.badge.mic") { AVCaptureDevice.showSystemUserInterface(.microphoneModes) }
                    Button(a.enregistre == nil ? "Enregistrer l’appel" : "Arrêter l’enregistrement", systemImage: a.enregistre == nil ? "record.circle" : "stop.circle") { if a.enregistre == nil { enregistrer = true } else { Task { await tel.enregistre(a) } } }
                } label: { HStack(spacing: 7) { Image(systemName: "cellularbars", variableValue: (tel.qualite?.perte ?? 0) > 5 ? 0.3 : (tel.qualite?.perte ?? 0) > 1 ? 0.6 : 1); if a.codec?.hd == true { Text("HD").fontWeight(.bold) }; if a.chiffree { Image(systemName: "lock.fill") } }.font(.footnote).padding(.horizontal, 14).frame(minWidth: 46, minHeight: 46) }
                    .glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel("Qualité et options")
            } else { Color.clear.frame(width: 46, height: 46) }
        }.frame(height: 50)
    }
    @ViewBuilder private func duree(_ a: EnCours) -> some View {
        if a.enregistre != nil { HStack(spacing: 6) { Circle().fill(.red).frame(width: 8, height: 8); temps(a) } } else { temps(a) }
    }
    private func temps(_ a: EnCours) -> some View { TimelineView(.periodic(from: .now, by: 1)) { t in Text(etat(a, t.date)).monospacedDigit() } }
    private func etat(_ a: EnCours, _ d: Date) -> String {
        switch a.phase {
        case .prepare, .cherche: "Appel…"
        case .sonne: "Ça sonne"
        case .entrant: "Appel entrant"
        case .parle: (tel.reunis ? "À trois, " : a.attente ? "En attente, " : a.attenteDistante ? "Mis en attente, " : "") + Duree.montre(a.duree(d))
        case let .fini(e): e?.titre ?? "Terminé"
        }
    }
    private func portrait(_ a: EnCours, _ p: Personne?) -> some View {
        VStack(spacing: 6) {
            ZStack { Circle().fill(.clear).frame(width: 190, height: 190).glassEffect(.clear, in: .circle); Circle().fill(.clear).frame(width: 158, height: 158).glassEffect(.clear, in: .circle); Pastille(nom: a.nom, personne: p, numero: a.numero, taille: 122) }.padding(.top, 6).padding(.bottom, 14)
            Text(a.nom).font(.system(size: 32, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.center).accessibilityIdentifier("appel-nom")
            duree(a).font(.title3).fontWeight(.medium).accessibilityIdentifier("appel-etat")
            if let l = donnees.ligne(a.ligne) { Label(l.nom, systemImage: l.icone.rawValue).labelStyle(Serre()).font(.subheadline).fontWeight(.medium).opacity(0.85) }
            if a.depuis != nil { noter.padding(.top, 14) }
            if case let .fini(e) = a.phase, let e { Text(e.conseil).multilineTextAlignment(.center).padding(.top, 14) }
        }
    }
    private var noter: some View { Button { note = true } label: { Label("Noter", systemImage: "square.and.pencil").fontWeight(.semibold).padding(.horizontal, 18).frame(height: 46) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("noter") }
    private func deux(_ a: EnCours, _ b: EnCours) -> some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                ForEach([a, b]) { x in
                    HStack(spacing: 14) {
                        Pastille(nom: x.nom, personne: carnet.qui(x.numero), numero: x.numero, taille: 52)
                        VStack(alignment: .leading) { Text(x.nom).font(.title3).fontWeight(.semibold).lineLimit(1); temps(x).font(.subheadline) }
                        Spacer()
                        if x.phase == .entrant { Button("Répondre", systemImage: "phone.fill") { tel.repond(x) }.labelStyle(.iconOnly).padding(14).background(Color.vertAppel, in: .circle); Button("Refuser", systemImage: "phone.down.fill") { tel.raccroche(x) }.labelStyle(.iconOnly).padding(14).background(Color.rougeAppel, in: .circle) } else { Image(systemName: x.attente ? "pause.fill" : "waveform").symbolEffect(.variableColor, isActive: !x.attente) }
                    }.padding(16).opacity(x.attente ? 0.8 : 1).glassEffect(.regular, in: .rect(cornerRadius: 28))
                }
                noter.padding(.top, 10)
            }
        }.padding(.top, 24)
    }
    private func boutons(_ a: EnCours) -> some View {
        let parle = a.depuis != nil, b = tel.autre
        return GlassEffectContainer(spacing: 12) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 16) {
                rond("Micro", a.muet ? "mic.slash.fill" : "mic.fill", a.muet, parle) { tel.coupe(a) }
                rond("Clavier", "circle.grid.3x3.fill", false, parle) { clavier = true; note = false }
                sortie
                if let b, b.depuis != nil {
                    rond("Permuter", "arrow.left.arrow.right", false, parle && !tel.reunis) { tel.permute() }
                    rond("Réunir", "arrow.triangle.merge", tel.reunis, parle && !tel.reunis) { tel.reunit() }
                    rond("Transférer", "arrow.right.to.line", false, parle && !tel.reunis) { tel.relie() }
                } else {
                    rond("Attente", "pause.fill", a.attente, parle) { tel.attends(a) }
                    rond("Ajouter", "person.fill.badge.plus", false, parle && b == nil) { feuille = .ajouter }
                    rond("Transférer", "arrow.right.to.line", false, parle && b == nil) { feuille = .transferer }
                }
            }
        }.padding(.bottom, 22)
    }
    @ViewBuilder private var sortie: some View {
        if tel.son.sorties.count > 2 {
            VStack(spacing: 6) {
                Menu { ForEach(tel.son.sorties) { s in Button { tel.son.choisis(s.id) } label: { Label(s.nom, systemImage: s.id == tel.son.choisie ? "checkmark" : s.image) } } } label: { Image(systemName: tel.son.sorties.first { $0.id == tel.son.choisie }?.image ?? "speaker.wave.2.fill").font(.system(size: 24)).frame(width: 70, height: 70) }.glassEffect(.regular.interactive(), in: .circle)
                Text("Son").font(.footnote).fontWeight(.medium)
            }
        } else { rond("Haut-parleur", "speaker.wave.2.fill", tel.son.hautParleur, true) { tel.son.choisis(tel.son.hautParleur ? "iphone" : "hp") } }
    }
    private func rond(_ t: String, _ i: String, _ actif: Bool, _ permis: Bool, _ f: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Button(action: f) { Image(systemName: i).font(.system(size: 24)).foregroundStyle(actif ? .black : .white).frame(width: 70, height: 70).contentShape(.circle) }
                .buttonStyle(.plain).glassEffect(actif ? .regular.tint(.white).interactive() : .regular.interactive(), in: .circle).accessibilityLabel(t).accessibilityIdentifier("appel-\(t)").accessibilityAddTraits(actif ? .isSelected : [])
            Text(t).font(.footnote).fontWeight(.medium)
        }.disabled(!permis).opacity(permis ? 1 : 0.4)
    }
    private func gros(_ t: String, _ i: String, _ c: Color, _ f: @escaping () -> Void) -> some View {
        Button(action: f) { Label(t, systemImage: i).font(.headline).lineLimit(1).frame(maxWidth: .infinity).frame(height: 60).contentShape(.capsule) }.buttonStyle(.plain).glassEffect(.regular.tint(c).interactive(), in: .capsule)
    }
    private func entrant(_ a: EnCours) -> some View {
        HStack(spacing: 12) { gros("Refuser", "phone.down.fill", .rougeAppel) { tel.raccroche(a) }.accessibilityIdentifier("refuser"); gros("Répondre", "phone.fill", .vertAppel) { tel.repond(a) }.accessibilityIdentifier("repondre") }
    }
    private func rate(_ a: EnCours, _ e: Echec) -> some View {
        VStack(spacing: 10) {
            gros("Rappeler", "phone.fill", .vertAppel) { let n = a.numero, l = a.ligne, m = a.masque; tel.ferme(); tel.appelle(n, ligne: l, masque: m) }
            if e == .reseau || e == .panne || e == .refus { gros("Passer par mon forfait", "antenna.radiowaves.left.and.right", .clear) { tel.parLeForfait(a.numero) } } else if e != .inexistant {
                gros(rappelFait ? "Rappel prévu" : "Me le rappeler dans 10 min", rappelFait ? "checkmark" : "bell", .clear) { Task { rappelFait = await tel.rappelle(a.numero, nom: a.nom, quand: .now.addingTimeInterval(600)) } }.disabled(rappelFait)
            }
            Button("Fermer") { tel.ferme() }.fontWeight(.semibold).frame(height: 44).accessibilityIdentifier("fermer")
        }.onAppear { rappelFait = false }
    }
}

/// Une note prise pendant l’appel, gardée sur la fiche de la personne.
private struct NoteEnAppel: View {
    let a: EnCours, ferme: () -> Void
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @State private var id = UUID()
    @State private var texte = ""
    @State private var rappel: String?
    @State private var choisir = false
    @FocusState private var ecrit: Bool
    var body: some View {
        let cle = donnees.cle(a.numero), avant = donnees.notes.filter { $0.cle == cle && $0.id != id }
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Note").fontWeight(.semibold); Spacer(); Button("Fermer la note", systemImage: "xmark", action: ferme).labelStyle(.iconOnly).frame(width: 40, height: 32) }
            TextField("Écris ici, c’est gardé tout seul", text: $texte, axis: .vertical).font(.title3).fontWeight(.medium).lineLimit(2...5).focused($ecrit).accessibilityIdentifier("note-appel")
            if !avant.isEmpty { VStack(alignment: .leading, spacing: 4) { Text("Déjà noté").font(.subheadline).fontWeight(.semibold); ForEach(avant.prefix(2)) { Text($0.texte).font(.subheadline).lineLimit(1).opacity(0.85) } } }
            Text("Me le rappeler").font(.subheadline).fontWeight(.semibold)
            HStack(spacing: 6) { ForEach(ChoixRappel.rapides, id: \.0) { r in puce(r.0, rappel == r.0) { prevois(r.0, r.1) } }; puce("Choisir", rappel == "Choisir") { choisir = true } }
        }
        .padding(18).glassEffect(.regular, in: .rect(cornerRadius: 30))
        .onAppear { ecrit = true }
        .onChange(of: texte) { _, t in
            let net = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if let i = donnees.notes.firstIndex(where: { $0.id == id }) { if net.isEmpty { donnees.notes.remove(at: i) } else { donnees.notes[i].texte = net } } else if !net.isEmpty { var n = Note(cle: cle, texte: net); n.id = id; donnees.notes.insert(n, at: 0) }
        }
        .sheet(isPresented: $choisir) { ChoixRappel { prevois("Choisir", $0) } }
    }
    private func prevois(_ t: String, _ d: Date) { Task { if await tel.rappelle(a.numero, nom: a.nom, quand: d) { rappel = t } else { tel.info = "Autorise les notifications dans Réglages." } } }
    private func puce(_ t: String, _ oui: Bool, _ f: @escaping () -> Void) -> some View { Button(action: f) { Text(t).font(.subheadline).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(oui ? .black : .white).frame(maxWidth: .infinity).frame(height: 40).background(oui ? AnyShapeStyle(.white) : AnyShapeStyle(.white.opacity(0.14)), in: .capsule) }.buttonStyle(.plain) }
}

/// Qui ajouter, ou à qui passer l’appel.
private struct ChoixPersonne: View {
    let titre: String, transfert: Bool
    let fais: (String, Bool) -> Void
    @Environment(Carnet.self) private var carnet
    @Environment(Donnees.self) private var donnees
    @Environment(\.dismiss) private var ferme
    @State private var q = ""
    @State private var choix: String?
    var body: some View {
        let n = Numeros.net(q), gens = q.isEmpty ? carnet.gens : carnet.gens.filter { p in Recherche.trouve(q, dans: p.nom) != nil || (n.count > 1 && p.numeros.contains { Numeros.net($0.valeur).contains(n) }) }
        NavigationStack {
            List {
                if n.count > 1 { rang(n) { Label(Numeros.enTapant(n), systemImage: "phone") } }
                ForEach(gens.prefix(200)) { p in rang(p.numeros[0].valeur) { HStack(spacing: 12) { Pastille(nom: p.nom, personne: p, taille: 36); VStack(alignment: .leading) { Text(p.nom).fontWeight(.semibold); Text(Numeros.joli(p.numeros[0].valeur, pays: donnees.pays)).font(.footnote).foregroundStyle(.secondary) } } } }
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nom ou numéro")
            .navigationTitle(titre).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer", systemImage: "xmark") { ferme() } } }
            .safeAreaBar(edge: .bottom) {
                if transfert, let choix { HStack { Button { fais(choix, false); ferme() } label: { Text("Lui parler d’abord").frame(maxWidth: .infinity) }.buttonStyle(.glass); Button { fais(choix, true); ferme() } label: { Text("Transférer").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent) }.controlSize(.large).padding() }
            }
        }.presentationDetents([.medium, .large])
    }
    private func rang(_ n: String, @ViewBuilder _ v: () -> some View) -> some View { let l = v(); return Button { if transfert { choix = n } else { fais(n, false); ferme() } } label: { HStack { l; Spacer(); if choix == n { Image(systemName: "checkmark").foregroundStyle(.tint) } } }.tint(.primary) }
}
