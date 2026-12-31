import Coeur
import SwiftUI
import VisionKit

/// Ajouter une ligne : coller, scanner ou taper ses codes. L’appli trouve le reste.
struct Connexion: View {
    let premiere: Bool
    private enum Etape { case accueil, main, essai, prete(Ligne, Int?), refusee, barree, muette }
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Navigation.self) private var nav
    @Environment(\.dismiss) private var ferme
    @State private var etape = Etape.accueil
    @State private var rienAColler = false
    /// Vide quand c’est le nom du serveur.
    @State private var domaine = ""
    @State private var codes = Codes()
    @State private var serveur = ""
    @State private var reglages = Reglages()
    @State private var scanne = false
    @State private var avance = false
    @State private var travail: Task<Void, Never>?
    @State private var manque: String?

    var body: some View {
        ZStack {
            FondAppel(teinte: .connexion)
            VStack(spacing: 0) {
                HStack { if retourPossible { Button("Retour", systemImage: premiere || !estAccueil ? "chevron.left" : "xmark") { retour() }.labelStyle(.iconOnly).font(.headline).frame(width: 46, height: 46).glassEffect(.regular.interactive(), in: .circle) }; Spacer() }.frame(height: 50)
                switch etape {
                case .accueil: accueil
                case .main: main
                case .essai: VStack(spacing: 16) { Spacer(); ProgressView().controlSize(.large); Text("Je cherche ta ligne").font(.title.bold()); Text("L’appli essaie chaque façon de se connecter.").multilineTextAlignment(.center); if tel.essayes.count > 1 { delais(tel.essayes).padding(.top, 14) }; Spacer() }
                case let .prete(l, d): prete(l, d)
                case .refusee: corrige("Codes refusés", "Le mot de passe d’une ligne n’est souvent pas celui de ton espace client. Cherche « SIP » ou « téléphonie » sur le site de ton opérateur.", serveurTrouve: true)
                case .barree: corrige("Connexion refusée", "Ton opérateur a refusé avant même de demander le mot de passe : tes codes ne sont sans doute pas en cause. Beaucoup de lignes fixes ne marchent que depuis la box de l’opérateur. Mets l’iPhone sur le Wi-Fi de la box elle-même, sans autre routeur ni VPN, puis réessaie.", serveurTrouve: true, quoi: ("Ta connexion internet", "Refusée"))
                case .muette: corrige("Serveur introuvable", tel.reseau.ouvert ? "Aucun serveur n’a répondu. Vérifie son adresse. Certains opérateurs ne répondent que depuis leur propre réseau : essaie aussi en Wi-Fi chez toi." : "L’iPhone n’a pas internet.", serveurTrouve: false)
                }
            }.padding(.horizontal, 20).padding(.bottom, 12)
        }
        .foregroundStyle(.white).tint(.white).environment(\.colorScheme, .dark)
        .sheet(isPresented: $scanne) { Scanner { t in scanne = false; lis(t) } }
        .onAppear { if let c = nav.codes { nav.codes = nil; codes = c; essaie() } }
        .onDisappear { travail?.cancel() }
        .alert(manque ?? "", isPresented: Binding { manque != nil } set: { if !$0 { manque = nil } }) {}
        .interactiveDismissDisabled(!estAccueil)
    }
    private var estAccueil: Bool { if case .accueil = etape { true } else { false } }
    private var retourPossible: Bool { if case .prete = etape { false } else { !(premiere && estAccueil) } }
    private func retour() { travail?.cancel(); if estAccueil { ferme() } else { withAnimation { etape = .accueil } } }

    private var accueil: some View {
        VStack(spacing: 12) {
            Spacer()
            Image("Logo").resizable().frame(width: 148, height: 148).clipShape(.rect(cornerRadius: 34, style: .continuous)).shadow(color: .black.opacity(0.3), radius: 24, y: 12).accessibilityLabel("Alovo").padding(.bottom, 28)
            Text(premiere ? "Toutes tes lignes,\ndans ton iPhone" : "Ajouter une ligne").font(.largeTitle.bold()).multilineTextAlignment(.center)
            Text("Colle les codes SIP de ton opérateur,\nquel qu’il soit. L’appli règle le reste.").multilineTextAlignment(.center)
            Spacer()
            blanc("Coller mes codes") { if let t = UIPasteboard.general.string, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { lis(t) } else { rienAColler = true } }.accessibilityIdentifier("coller")
                .alert("Rien à coller", isPresented: $rienAColler) {} message: { Text("Copie d’abord les codes SIP donnés par ton opérateur, puis reviens ici. Si iOS demande, choisis Autoriser.") }
            HStack(spacing: 12) {
                if DataScannerViewController.isSupported { verre("Scanner", "qrcode.viewfinder") { scanne = true } }
                verre("À la main", "square.and.pencil") { codes = Codes(); serveur = ""; domaine = ""; etape = .main }.accessibilityIdentifier("a-la-main")
            }
        }
    }
    private var main: some View {
        VStack(spacing: 14) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    titre("Ajouter une ligne")
                    carte { champ("Identifiant", $codes.utilisateur, id: "identifiant"); trait; HStack { Text("Mot de passe"); MotDePasse(texte: $codes.motDePasse).multilineTextAlignment(.trailing) }; trait; champ("Serveur", $serveur, id: "serveur") }
                    Text("Ou choisis ton opérateur").fontWeight(.semibold)
                    HStack { ForEach(Operateur.connus) { o in Button(o.nom) { serveur = o.serveur }.font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(height: 42).glassEffect(serveur == o.serveur ? .regular.tint(.white.opacity(0.3)).interactive() : .regular.interactive(), in: .capsule) } }
                    carte {
                        Button { withAnimation { avance.toggle() } } label: { HStack { Text("Réglages avancés"); Spacer(); Image(systemName: avance ? "chevron.up" : "chevron.down") }.contentShape(.rect) }.accessibilityIdentifier("avance")
                        if avance {
                            trait; champ("Domaine", $domaine, vide: "Comme le serveur", id: "domaine"); trait; champ("Numéro de la ligne", $codes.numero, vide: "Facultatif", id: "numero"); trait; champ("Nom d’authentification", $codes.identifiant, vide: "Comme l’identifiant"); trait
                            HStack { Text("Transport"); Spacer(); Picker("Transport", selection: $reglages.transport) { Text("Automatique").tag(Transport?.none); ForEach(Transport.allCases) { Text($0.rawValue).tag(Transport?.some($0)) } } }; trait
                            Toggle("Accepter un certificat privé", isOn: $reglages.certificatPrive)
                        }
                    }
                }
            }.scrollDismissesKeyboard(.interactively).scrollIndicators(.hidden)
            blanc("Continuer") { range(serveur) }.accessibilityIdentifier("continuer")
        }
    }
    private func prete(_ l: Ligne, _ d: Int?) -> some View {
        let plusieurs = tel.serveurs[l.id] ?? []
        return VStack(alignment: .leading, spacing: 16) {
            ScrollView { VStack(alignment: .leading, spacing: 16) {
            titre("Ta ligne répond")
            carte { HStack { Text("Nom"); TextField("Nom", text: Binding { donnees.ligne(l.id)?.nom ?? l.nom } set: { v in donnees.change(l.id) { $0.nom = v } }).multilineTextAlignment(.trailing).fontWeight(.semibold).accessibilityIdentifier("nom-ligne") }; trait; HStack { Text("Icône"); Spacer(); Picker("Icône", selection: Binding { donnees.ligne(l.id)?.icone ?? l.icone } set: { v in donnees.change(l.id) { $0.icone = v } }) { ForEach(Icone.allCases, id: \.self) { Image(systemName: $0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(width: 190) }; trait; dit("Numéro", l.affiche); trait; dit("Serveur", l.chemin?.hote ?? l.domaine) }
            Text("Réglée toute seule").fontWeight(.semibold)
            carte { dit("Codes", "Acceptés", coche: true); trait; dit("Connexion", l.chemin?.transport == .tls ? "Chiffrée" : l.chemin?.transport.rawValue ?? "SIP", coche: true); if let d, plusieurs.count < 2 { trait; dit("Délai", "\(d) ms", coche: true) } }
            if plusieurs.count > 1 { Text("Délai de chaque serveur").fontWeight(.semibold); delais(plusieurs, l.chemin) }
            if l.chemin?.transport != .tls { Text("Ton opérateur ne chiffre pas cette ligne, comme pour la plupart des lignes fixes.").font(.subheadline) }
            } }.scrollIndicators(.hidden)
            blanc("Ouvrir ma ligne") { if donnees.ligne(l.id)?.nom.trimmingCharacters(in: .whitespaces).isEmpty == true { donnees.change(l.id) { $0.nom = l.nom } }; tel.presente(); ferme() }.accessibilityIdentifier("ouvrir")
        }
    }
    private func corrige(_ t: String, _ d: String, serveurTrouve: Bool, quoi: (String, String) = ("Identifiant et mot de passe", "Refusés")) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    titre(t)
                    carte { dit("Serveur", serveurTrouve ? "Trouvé" : "Muet", coche: serveurTrouve); if serveurTrouve { trait; dit(quoi.0, quoi.1, coche: false) } }
                    if tel.essayes.count > 1 { delais(tel.essayes) }
                    Text("Corrige et réessaie").fontWeight(.semibold)
                    carte { champ("Identifiant", $codes.utilisateur, id: "identifiant"); trait; HStack { Text("Mot de passe"); MotDePasse(texte: $codes.motDePasse).multilineTextAlignment(.trailing) }; trait; champ("Serveur", $serveur); trait; champ("Domaine", $domaine, vide: "Comme le serveur") }
                    Text(d).font(.subheadline)
                    if !tel.refus.isEmpty { Text(tel.refus.joined(separator: "\n")).font(.caption.monospaced()).opacity(0.75).textSelection(.enabled) }
                }
            }.scrollIndicators(.hidden)
            blanc("Réessayer") { range(serveur) }
        }
    }

    private func lis(_ t: String) {
        codes = Codes(texte: t); serveur = codes.serveurs.isEmpty ? codes.domaine : codes.serveurs.joined(separator: ", ")
        domaine = codes.domaine == serveur.split(whereSeparator: { ":,".contains($0) }).first.map(String.init) ? "" : codes.domaine
        verifie()
    }
    /// Ce qui est tapé, remis en ordre. Plusieurs serveurs se séparent par une virgule ou une espace.
    private func range(_ s: String) {
        codes.serveurs = s.split { $0 == "," || $0 == ";" || $0.isWhitespace }.map { Codes.hote(String($0)) }.filter { !$0.isEmpty }
        codes.domaine = Codes.hote(domaine); codes.range(); verifie()
    }
    private func verifie() {
        guard codes.complets else { manque = "Il manque \(codes.manque.joined(separator: ", "))."; etape = .main; return }
        essaie()
    }
    private func essaie() {
        let nom = codes.nom.isEmpty ? (donnees.lignes.isEmpty ? "Maison" : donnees.lignes.count == 1 ? "Bureau" : "Ligne \(donnees.lignes.count + 1)") : codes.nom, c = codes, r = reglages
        etape = .essai; tel.enInstallation = true
        travail = Task {
            let x = await tel.installe(c, nom: nom, icone: donnees.lignes.isEmpty ? .maison : .bureau, reglages: r)
            guard !Task.isCancelled else { return }
            withAnimation { switch x { case let .reussie(l, d): etape = .prete(l, d); case .refusee: etape = .refusee; case .barree: etape = .barree; case .muette: etape = .muette } }
        }
    }

    private func titre(_ t: String) -> some View { Text(t).font(.largeTitle.bold()).frame(maxWidth: .infinity).padding(.vertical, 8) }
    private func carte(@ViewBuilder _ v: () -> some View) -> some View { VStack(alignment: .leading, spacing: 13, content: v).padding(18).glassEffect(.regular, in: .rect(cornerRadius: 28)) }
    private func delais(_ l: [DelaiServeur], _ c: Chemin? = nil) -> some View { carte { ForEach(l) { s in if s.id != l.first?.id { trait }; RangServeur(s: s, choisi: s.est(c)) } } }
    private var trait: some View { Rectangle().fill(.white.opacity(0.18)).frame(height: 0.5) }
    private func champ(_ t: String, _ b: Binding<String>, vide: String = "", id: String = "") -> some View { HStack { Text(t).layoutPriority(1); TextField(vide, text: b).multilineTextAlignment(.trailing).fontWeight(.semibold).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier(id) } }
    private func dit(_ t: String, _ v: String, coche: Bool? = nil) -> some View { HStack { Text(t); Spacer(); Text(v).fontWeight(.semibold).lineLimit(1); if let coche { Image(systemName: coche ? "checkmark.circle.fill" : "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(coche ? Color.vertAppel : .white, coche ? .white : .red).font(.title3) } } }
    private func blanc(_ t: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Text(t).font(.headline).foregroundStyle(Color(0x0F3F9E)).frame(maxWidth: .infinity).frame(height: 58).contentShape(.capsule) }.buttonStyle(.plain).glassEffect(.regular.tint(.white).interactive(), in: .capsule) }
    private func verre(_ t: String, _ i: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Label(t, systemImage: i).fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 54).contentShape(.capsule) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule) }
}

private struct Scanner: UIViewControllerRepresentable {
    let lu: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController { let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true); c.delegate = context.coordinator; try? c.startScanning(); return c }
    func updateUIViewController(_ c: DataScannerViewController, context: Context) { if !c.isScanning { try? c.startScanning() } }
    func makeCoordinator() -> Suivi { Suivi(lu) }
    final class Suivi: NSObject, DataScannerViewControllerDelegate {
        let lu: (String) -> Void
        private var fait = false
        init(_ lu: @escaping (String) -> Void) { self.lu = lu }
        func dataScanner(_ d: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) { for case let .barcode(b) in items { if !fait, let t = b.payloadStringValue { fait = true; lu(t) } } }
    }
}
