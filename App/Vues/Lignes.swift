import Coeur
import CoreImage.CIFilterBuiltins
import SwiftUI

struct MesLignes: View {
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Navigation.self) private var nav
    var body: some View {
        List {
            Section {
                ForEach(donnees.lignes) { l in
                    HStack(spacing: 12) {
                        Button { donnees.choisis(l.id) } label: { HStack(spacing: 12) { Pastille(ligne: l, taille: 44); VStack(alignment: .leading) { Text(l.nom).fontWeight(.semibold); HStack(spacing: 6) { Voyant(etat: tel.etat(l.id)); Text(l.affiche + (tel.etat(l.id) == .prete ? "" : ", " + tel.etat(l.id).texte.lowercased())).font(.subheadline).foregroundStyle(.secondary) } }; Spacer(); if donnees.defaut?.id == l.id { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) } }.contentShape(.rect) }.buttonStyle(.plain)
                        Button("Régler \(l.nom)", systemImage: "slider.horizontal.3") { nav.va(.ligne(l.id)) }.labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                    }
                }
            } footer: { Text("La ligne cochée sert pour appeler. Elles peuvent toutes recevoir.") }
            Section { Button("Ajouter une ligne", systemImage: "plus") { nav.connexion = true }.disabled(donnees.lignes.count >= 8) }
        }.navigationTitle("Mes lignes")
    }
}

struct PageLigne: View {
    let id: UUID
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Navigation.self) private var nav
    @Environment(\.dismiss) private var retour
    @State private var test: String?
    @State private var enTest = false
    @State private var supprimer = false
    @State private var renomme = false
    @State private var partage = false
    @State private var nom = ""
    var body: some View {
        if let l = donnees.ligne(id) {
            let e = tel.etat(id)
            List {
                Section {
                    VStack(spacing: 4) { Pastille(ligne: l, taille: 84).padding(.bottom, 6); Text(l.nom).font(.title.bold()); HStack(spacing: 6) { Voyant(etat: e); Text("\(e.texte), \(l.affiche)").foregroundStyle(.secondary) } }.frame(maxWidth: .infinity)
                }.listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                if e == .refusee { panne("Codes refusés", "L’opérateur ne reconnaît plus l’identifiant ou le mot de passe.", "Corriger les codes") { nav.va(.codes(id)) } } else if e == .barree { panne("Refusée sur ce réseau", "Ton opérateur n’accepte pas cette connexion internet. Essaie sur le Wi-Fi de sa box, sans VPN.", "Réessayer") { tel.connecte(id, sonde: true) } } else if case let .panne(d) = e { panne("Le serveur ne répond pas", "Depuis \(d.formatted(.dateTime.hour().minute())). Si ça dure, appelle ton opérateur.", "Réessayer") { tel.connecte(id, sonde: true) } }
                Section {
                    HStack { chiffre("clock", tel.delais[id].map { "\($0) ms" } ?? "?", "Réponse"); Divider(); chiffre("point.3.connected.trianglepath.dotted", l.chemin?.transport.rawValue ?? "?", l.chemin?.v6 == true ? "IPv6" : "IPv4"); Divider(); chiffre(l.chemin?.transport == .tls ? "lock.fill" : "lock.open.fill", l.chemin?.transport == .tls ? "Chiffrée" : "Non chiffrée", "Connexion") }
                    Button { enTest = true; test = nil; Task { let d = await tel.teste(id); test = tel.etat(id) == .prete ? "Tout va bien" + (d.map { ", \($0) ms" } ?? "") : d == nil ? "Le serveur ne répond pas" : "La ligne est refusée"; enTest = false } } label: { HStack { Spacer(); if enTest { ProgressView() } else { Text(test ?? "Tester la ligne").fontWeight(.semibold) }; Spacer() } }.disabled(enTest)
                }
                if let s = tel.serveurs[id], s.count > 1 { Section("Délai de chaque serveur") { ForEach(s) { RangServeur(s: $0, choisi: $0.est(l.chemin)) } } }
                Section {
                    Toggle(isOn: lien(\.sonne)) { rang("Sonner sur cet iPhone", "Quand l’appli est ouverte", "bell.fill", .red) }
                    Toggle(isOn: Binding { l.horaires != nil } set: { v in donnees.change(id) { $0.horaires = v ? Horaires() : nil } }) { rang("Seulement aux horaires", l.horaires?.texte ?? "Tout le temps", "clock.fill", .indigo) }
                    if let h = l.horaires { ReglageHoraires(h: Binding { h } set: { v in donnees.change(id) { $0.horaires = v } }) }
                    Toggle(isOn: lien(\.deuxieme)) { rang("Accepter un deuxième appel", nil, "person.fill.badge.plus", .teal) }
                    NavigationLink(value: Page.renvois(id)) { HStack { rang("Renvois", nil, "arrowshape.turn.up.right.fill", .orange); Spacer(); let n = donnees.renvois.count { $0.key.hasPrefix(id.uuidString) && $0.value.actif }; Text(n == 0 ? "Aucun" : "\(n)").foregroundStyle(.secondary) } }
                } header: { Text("Appels reçus") } footer: { Text("Appli fermée, cette ligne ne sonne pas encore : iOS l’endort peu après qu’on la quitte.") }
                Section("Opérateur") {
                    NavigationLink(value: Page.codes(id)) { rang("Codes et serveur", nil, "globe", .blue) }
                    HStack { rang("Messagerie", nil, "recordingtape", .purple); TextField("Numéro", text: lien(\.messagerie)).keyboardType(.phonePad).multilineTextAlignment(.trailing).foregroundStyle(.secondary) }
                    NavigationLink(value: Page.avance(id)) { HStack { rang("Réglages avancés", nil, "slider.horizontal.3", .gray); Spacer(); Text(l.reglages.changes == 0 ? "Automatiques" : "\(l.reglages.changes) changé\(l.reglages.changes > 1 ? "s" : "")").foregroundStyle(.secondary) } }
                }
            }
            .listSectionSpacing(.compact).navigationBarTitleDisplayMode(.inline)
            .toolbar { Menu("Plus", systemImage: "ellipsis") {
                Button("Renommer", systemImage: "pencil") { nom = l.nom; renomme = true }
                Picker("Icône", systemImage: "circle.grid.2x2", selection: lien(\.icone)) { ForEach(Icone.allCases, id: \.self) { Image(systemName: $0.rawValue).tag($0) } }.pickerStyle(.menu)
                Button("Passer sur un autre iPhone", systemImage: "qrcode") { partage = true }
                Button("Supprimer la ligne", systemImage: "trash", role: .destructive) { supprimer = true }
            } }
            .alert("Renommer la ligne", isPresented: $renomme) { TextField("Nom", text: $nom); Button("Annuler", role: .cancel) {}; Button("OK") { let n = nom.trimmingCharacters(in: .whitespaces); if !n.isEmpty { donnees.change(id) { $0.nom = n } } } }
            .confirmationDialog("Supprimer \(l.nom) ?", isPresented: $supprimer, titleVisibility: .visible) { Button("Supprimer", role: .destructive) { retour(); tel.supprime(id) } } message: { Text("Ses codes sont effacés de l’iPhone. Tes appels et tes notes restent.") }
            .sheet(isPresented: $partage) { PartageLigne(ligne: l) }
            .task { await tel.mesureServeurs(id) }
        }
    }
    private func lien<T>(_ k: WritableKeyPath<Ligne, T>) -> Binding<T> { Binding { donnees.ligne(id)![keyPath: k] } set: { v in donnees.change(id) { $0[keyPath: k] = v } } }
    private func chiffre(_ i: String, _ t: String, _ d: String) -> some View { VStack(spacing: 3) { Image(systemName: i).font(.footnote).foregroundStyle(.secondary); Text(t).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.7); Text(d).font(.footnote).foregroundStyle(.secondary) }.frame(maxWidth: .infinity) }
    private func panne(_ t: String, _ d: String, _ b: String, _ f: @escaping () -> Void) -> some View { Section { VStack(alignment: .leading, spacing: 8) { Label(t, systemImage: "exclamationmark.triangle").fontWeight(.semibold).foregroundStyle(.red); Text(d).font(.subheadline).foregroundStyle(.secondary); Button(action: f) { Text(b).fontWeight(.semibold).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large) } } }
}
func rang(_ t: String, _ d: String?, _ i: String, _ c: Color) -> some View { HStack(spacing: 12) { Carre(i, c); VStack(alignment: .leading) { Text(t); if let d { Text(d).font(.footnote).foregroundStyle(.secondary) } } } }

private struct ReglageHoraires: View {
    @Binding var h: Horaires
    var body: some View {
        HStack { ForEach([(2, "L", "lundi"), (3, "M", "mardi"), (4, "M", "mercredi"), (5, "J", "jeudi"), (6, "V", "vendredi"), (7, "S", "samedi"), (1, "D", "dimanche")], id: \.0) { j in let oui = h.jours.contains(j.0); Button { if oui { h.jours.remove(j.0) } else { h.jours.insert(j.0) } } label: { Text(j.1).font(.subheadline.bold()).foregroundStyle(oui ? .white : .primary).frame(width: 34, height: 34).background(oui ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle) }.buttonStyle(.plain).accessibilityLabel(j.2).accessibilityAddTraits(oui ? .isSelected : []).frame(maxWidth: .infinity) } }
        DatePicker("De", selection: heure(\.debut), displayedComponents: .hourAndMinute)
        DatePicker("À", selection: heure(\.fin), displayedComponents: .hourAndMinute)
    }
    private func heure(_ k: WritableKeyPath<Horaires, Int>) -> Binding<Date> { let c = Calendar.current; return Binding { c.date(bySettingHour: h[keyPath: k] / 60, minute: h[keyPath: k] % 60, second: 0, of: .now) ?? .now } set: { let x = c.dateComponents([.hour, .minute], from: $0); h[keyPath: k] = (x.hour ?? 0) * 60 + (x.minute ?? 0) } }
}

/// Le QR code contient le mot de passe : il ne s’affiche que si on le demande.
private struct PartageLigne: View {
    let ligne: Ligne
    @State private var montre = false
    @Environment(\.dismiss) private var ferme
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if montre, let i = Self.code(Partage.texte(ligne, motDePasse: Coffre.lis(ligne.id.uuidString))) { Image(uiImage: i).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 260).padding(16).background(.white, in: .rect(cornerRadius: 24)); Text("Sur l’autre iPhone : Ajouter une ligne, puis Scanner.").multilineTextAlignment(.center) } else {
                    Image(systemName: "qrcode").font(.system(size: 64)).foregroundStyle(.secondary)
                    Text("Ce code contient le mot de passe de ta ligne. Ne le montre à personne d’autre.").multilineTextAlignment(.center)
                    Button("Afficher le code") { montre = true }.buttonStyle(.glassProminent).controlSize(.large)
                }
            }.padding(24).navigationTitle(ligne.nom).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer", systemImage: "xmark") { ferme() } } }
        }.presentationDetents([.medium, .large])
    }
    private static func code(_ t: String) -> UIImage? { let f = CIFilter.qrCodeGenerator(); f.message = Data(t.utf8); guard let i = f.outputImage?.transformed(by: .init(scaleX: 6, y: 6)), let c = CIContext().createCGImage(i, from: i.extent) else { return nil }; return UIImage(cgImage: c) }
}

struct PageCodes: View {
    let id: UUID
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(\.dismiss) private var retour
    @State private var l: Ligne?
    @State private var mdp = ""
    @State private var serveurs = ""
    var body: some View {
        Form {
            if l != nil {
                Section("Codes") {
                    champ("Numéro", texte(\.numero)); champ("Utilisateur", texte(\.utilisateur)); champ("Identifiant", texte(\.identifiant))
                    HStack { Text("Mot de passe"); MotDePasse(texte: $mdp).multilineTextAlignment(.trailing) }
                }
                Section { champ("Domaine", texte(\.domaine)); TextField("Un serveur par ligne", text: $serveurs, axis: .vertical).lineLimit(1...5).textInputAutocapitalization(.never).autocorrectionDisabled() } header: { Text("Serveur") } footer: { Text("Sans serveur, l’appli utilise le domaine. S’il y en a plusieurs, elle prend le plus rapide.") }
            }
        }
        .navigationTitle("Codes et serveur").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Enregistrer", systemImage: "checkmark") {
            guard var n = l else { return }
            n.domaine = Codes.hote(n.domaine); n.serveurs = serveurs.split(whereSeparator: { $0.isNewline || $0 == "," }).map { Codes.hote(String($0)) }.filter { !$0.isEmpty }; n.chemin = nil
            Coffre.garde(id.uuidString, mdp); donnees.change(id) { $0 = n }; tel.reapplique(id); retour()
        }.disabled(mdp.isEmpty || l?.utilisateur.isEmpty != false) } }
        .onAppear { guard l == nil else { return }; l = donnees.ligne(id); mdp = Coffre.lis(id.uuidString); serveurs = l?.serveurs.joined(separator: "\n") ?? "" }
    }
    private func texte(_ k: WritableKeyPath<Ligne, String>) -> Binding<String> { Binding { l?[keyPath: k] ?? "" } set: { l?[keyPath: k] = $0.trimmingCharacters(in: .whitespaces) } }
    private func champ(_ t: String, _ b: Binding<String>) -> some View { HStack { Text(t); TextField("Aucun", text: b).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled().foregroundStyle(.secondary) } }
}

/// Un mot de passe que l’on peut relire.
struct MotDePasse: View {
    @Binding var texte: String
    @State private var visible = false
    var body: some View {
        HStack { Group { if visible { TextField("Mot de passe", text: $texte).textInputAutocapitalization(.never).autocorrectionDisabled() } else { SecureField("Mot de passe", text: $texte) } }.accessibilityIdentifier("mdp"); Button(visible ? "Cacher" : "Afficher", systemImage: visible ? "eye.slash" : "eye") { visible.toggle() }.labelStyle(.iconOnly).buttonStyle(.borderless) }
    }
}

struct Avance: View {
    let id: UUID
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @State private var avant: Reglages?
    @State private var cle = ""
    @State private var cleAvant = ""
    var body: some View {
        if let l = donnees.ligne(id) {
            let r = l.reglages
            Form {
                Section {
                    Picker("Pays", selection: lien(\.pays)) { ForEach(Pays.tous) { Text("\($0.nom), +\($0.indicatif)").tag($0.indicatif) } }
                    Picker("Format envoyé", selection: lien(\.format)) { Text("Automatique").tag(FormatNumero.automatique); Text("06…").tag(FormatNumero.national); Text("+33…").tag(FormatNumero.plus); Text("0033…").tag(FormatNumero.zeros); Text("33…").tag(FormatNumero.nu) }
                    champ("Préfixe pour sortir", "Aucun", lien(\.sortie)).keyboardType(.phonePad)
                } header: { Text("Numéros") } footer: { Text("Le 06 39 98 41 07 part en \(Numeros.compose("0639984107", format: l.format, pays: r.pays, sortie: r.sortie)).") }
                Section {
                    ForEach(r.codecs) { c in HStack { Text(c.rawValue); if c.hd { Text("HD").font(.caption.bold()).foregroundStyle(.secondary) } } }.onMove { a, b in donnees.change(id) { $0.reglages.codecs.move(fromOffsets: a, toOffset: b) } }.onDelete { i in if r.codecs.count > i.count { donnees.change(id) { $0.reglages.codecs.remove(atOffsets: i) } } }
                    let reste = Codec.allCases.filter { !r.codecs.contains($0) }
                    if !reste.isEmpty { Menu("Ajouter un codec", systemImage: "plus") { ForEach(reste) { c in Button(c.rawValue) { donnees.change(id) { $0.reglages.codecs.append(c) } } } } }
                } header: { HStack { Text("Codecs, du préféré au dernier"); Spacer(); EditButton().font(.footnote) } }
                Section("Voix") {
                    Picker("Chiffrer la voix (SRTP)", selection: lien(\.chiffrement)) { Text("Si possible").tag(Chiffrement.siPossible); Text("Toujours").tag(Chiffrement.toujours); Text("Jamais").tag(Chiffrement.jamais) }
                    Picker("Touches (DTMF)", selection: lien(\.touches)) { Text("Automatique").tag(Touches.automatique); Text("RFC 2833").tag(Touches.rtp); Text("SIP INFO").tag(Touches.info); Text("Dans le son").tag(Touches.son) }
                    Picker("En 4G et 5G", selection: lien(\.economiser)) { Text("Comme en Wi-Fi").tag(false); Text("Économiser").tag(true) }
                }
                Section("Connexion") {
                    Picker("Transport", selection: lien(\.transport)) { Text("Automatique").tag(Transport?.none); ForEach(Transport.allCases) { Text($0.rawValue).tag(Transport?.some($0)) } }
                    Picker("Certificat TLS", selection: lien(\.certificatPrive)) { Text("Vérifié").tag(false); Text("Accepter un certificat privé").tag(true) }
                    Picker("Adresses IP", selection: lien(\.adresses)) { Text("Automatique").tag(Adresses.automatique); Text("IPv4").tag(Adresses.v4); Text("IPv6").tag(Adresses.v6) }
                    Picker("Se réinscrire", selection: lien(\.duree)) { Text("Automatique").tag(0); Text("1 minute").tag(60); Text("2 minutes").tag(120); Text("10 minutes").tag(600); Text("30 minutes").tag(1800); Text("1 heure").tag(3600) }
                    Picker("Garder le contact", selection: lien(\.contact)) { Text("Automatique").tag(0); Text("10 secondes").tag(10); Text("30 secondes").tag(30); Text("1 minute").tag(60); Text("Jamais").tag(-1) }
                    Picker("Passer la box (NAT)", selection: lien(\.passage)) { Text("Automatique").tag(Passage.automatique); Text("STUN").tag(Passage.stun); Text("TURN et ICE").tag(Passage.turn); Text("Rien").tag(Passage.rien) }
                    if r.passage == .stun || r.passage == .turn { champ("Serveur", r.passage == .stun ? "Automatique" : "turn.exemple.com", lien(\.serveurPassage)) }
                    if r.passage == .turn { champ("Compte", "Nom", lien(\.comptePassage)); HStack { Text("Mot de passe"); MotDePasse(texte: $cle).multilineTextAlignment(.trailing) } }
                }
                Section { champ("Nom affiché", "Automatique", lien(\.nomAffiche)); champ("Numéro présenté", "Automatique", lien(\.numeroPresente)) } header: { Text("Mon identité") } footer: { Text("Beaucoup d’opérateurs n’acceptent que les numéros de ton contrat.") }
                Section { Button("Tout remettre en automatique") { donnees.change(id) { $0.reglages = Reglages(); $0.formatAppris = nil } }.frame(maxWidth: .infinity).disabled(r.changes == 0) }
            }
            .navigationTitle("Réglages avancés").navigationBarTitleDisplayMode(.inline)
            .onAppear { avant = r; cle = Coffre.lis(id.uuidString + ".passage"); cleAvant = cle }
            .onDisappear { guard avant != donnees.ligne(id)?.reglages || cle != cleAvant, donnees.ligne(id) != nil else { return }; if cle != cleAvant { Coffre.garde(id.uuidString + ".passage", cle) }; donnees.change(id) { $0.chemin = nil }; tel.reapplique(id) }
        }
    }
    private func lien<T>(_ k: WritableKeyPath<Reglages, T>) -> Binding<T> { Binding { (donnees.ligne(id)?.reglages ?? Reglages())[keyPath: k] } set: { v in donnees.change(id) { $0.reglages[keyPath: k] = v } } }
    private func champ(_ t: String, _ vide: String, _ b: Binding<String>) -> some View { HStack { Text(t); TextField(vide, text: b).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled().foregroundStyle(.secondary) } }
}

/// Les renvois se règlent chez l’opérateur, par des codes composés à sa place.
struct Renvois: View {
    let id: UUID
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @State private var vers: [String: String] = [:]
    @State private var enCours: String?
    @State private var info: String?
    private let cas = [("21", "Tous les appels"), ("69", "Si je suis occupé"), ("61", "Si je ne réponds pas")]
    var body: some View {
        Form {
            ForEach(cas, id: \.0) { c, titre in
                let k = "\(id.uuidString).\(c)", r = donnees.renvois[k] ?? Renvoi()
                Section(titre) {
                    TextField("Numéro qui reçoit", text: Binding { vers[c] ?? r.vers } set: { vers[c] = $0 }).keyboardType(.phonePad)
                    Button { regle(c, k, !r.actif, vers[c] ?? r.vers) } label: { HStack { Text(r.actif ? "Arrêter le renvoi" : "Activer le renvoi"); Spacer(); if enCours == c { ProgressView() } else if r.actif { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) } } }.disabled(enCours != nil || (!r.actif && Numeros.net(vers[c] ?? r.vers).count < 2))
                }
            }
            Section {} footer: { Text("L’appli compose les codes habituels en France, *21*, *69* et *61*. Si ton opérateur en utilise d’autres, règle les renvois sur son site. Ils marchent même iPhone éteint.") }
        }
        .navigationTitle("Renvois").navigationBarTitleDisplayMode(.inline)
        .alert(info ?? "", isPresented: Binding { info != nil } set: { if !$0 { info = nil } }) {}
    }
    private func regle(_ c: String, _ k: String, _ oui: Bool, _ n: String) {
        enCours = c
        Task {
            let bien = await tel.envoieCode(oui ? "*\(c)*\(Numeros.net(n))#" : "#\(c)#", ligne: id)
            if bien { donnees.renvois[k] = Renvoi(actif: oui, vers: n) } else { info = "L’opérateur n’a pas accepté ce renvoi." }
            enCours = nil
        }
    }
}
