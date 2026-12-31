import Coeur
import SwiftUI

let touches: [(Character, String)] = [("1", ""), ("2", "ABC"), ("3", "DEF"), ("4", "GHI"), ("5", "JKL"), ("6", "MNO"), ("7", "PQRS"), ("8", "TUV"), ("9", "WXYZ"), ("*", ""), ("0", "+"), ("#", "")]

struct Clavier: View {
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @Environment(Navigation.self) private var nav
    @State private var ligne: UUID?
    @State private var nouveau = false

    var body: some View {
        let t = nav.tape, trouves = Recherche.parTouches(t, carnet.gens, pays: donnees.pays), exact = carnet.qui(t)
        VStack(spacing: 0) {
            Group {
                if !trouves.isEmpty {
                    List { Section(trouves.count == 1 ? "1 personne trouvée" : "\(trouves.count) personnes trouvées") { ForEach(trouves.prefix(12)) { x in RangPersonne(personne: x.personne, numero: x.numero, nom: surligne(x)) } } }.scrollContentBackground(.hidden).listSectionSpacing(.compact).environment(\.defaultMinListRowHeight, 40)
                        // La liste s’efface en douceur au-dessus du numéro.
                        .mask(VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 36) }).padding(.bottom, 6)
                } else { Spacer(minLength: 0) }
            }.frame(maxHeight: .infinity)
            Text(Numeros.enTapant(t).isEmpty ? " " : Numeros.enTapant(t)).font(.system(size: 34, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 24).accessibilityIdentifier("tape")
                .contextMenu { Button("Copier", systemImage: "doc.on.doc") { UIPasteboard.general.string = t }; PasteButton(payloadType: String.self) { l in colle(l.first ?? "") } }
            HStack {
                if let exact { Text(exact.nom).foregroundStyle(.secondary) } else if t.count > 5, trouves.isEmpty { Button("Ajouter aux contacts") { nouveau = true } }
            }.font(.subheadline).frame(height: 30).padding(.bottom, 6)
            Pave { c in Son.touche(c); nav.tape.append(c) } long: { c in if c == "0" { nav.tape.append("+") } else if c == "1", nav.tape.isEmpty, let l = donnees.defaut, !l.messagerie.isEmpty { tel.appelle(l.messagerie, nom: "Messagerie", ligne: l.id) } }.padding(.horizontal, 20)
            // Les trois mêmes colonnes que les touches.
            HStack(spacing: 12) {
                choixDeLigne.frame(maxWidth: .infinity)
                Button { appelle() } label: { Image(systemName: "phone.fill").font(.system(size: 30)).foregroundStyle(.white).frame(maxWidth: .infinity).frame(height: 68).contentShape(.capsule) }.buttonStyle(.plain).glassEffect(.regular.tint(.vertAppel).interactive(), in: .capsule).accessibilityLabel("Appeler").accessibilityIdentifier("appeler")
                // « Coller » n’a de sens que vide, « Effacer » que rempli : ils se partagent la place, loin du numéro.
                Group {
                    if t.isEmpty { PasteButton(payloadType: String.self) { l in colle(l.first ?? "") }.labelStyle(.titleAndIcon).buttonBorderShape(.capsule).tint(.gray) } else {
                        Button { if !nav.tape.isEmpty { nav.tape.removeLast() } } label: { Image(systemName: "delete.left").font(.title2).frame(maxWidth: .infinity).frame(height: 60).contentShape(.rect) }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Effacer")
                            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in nav.tape = "" })
                    }
                }.frame(maxWidth: .infinity)
            }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
        }
        .background(Color(.systemGroupedBackground)).toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $nouveau) { EditeContact(personne: nil, numero: t) }
    }
    private var courante: Ligne? { donnees.ligne(ligne) ?? donnees.defaut }
    @ViewBuilder private var choixDeLigne: some View {
        if donnees.lignes.count > 1, let l = courante {
            Menu { Picker("Appeler depuis", selection: Binding { l.id } set: { ligne = $0 }) { ForEach(donnees.lignes) { Label($0.nom, systemImage: $0.icone.rawValue).tag($0.id) } } } label: { VStack(spacing: 3) { Image(systemName: l.icone.rawValue).font(.system(size: 19)); Text(l.nom).font(.footnote).fontWeight(.medium).lineLimit(1) } }.accessibilityLabel("Appeler depuis \(l.nom)")
        } else { Color.clear.frame(height: 1) }
    }
    private func colle(_ s: String) { let a = AdresseSIP(s); nav.tape = a.utilisateur.isEmpty ? Numeros.net(s) : a.utilisateur }
    /// Le bouton vert appelle exactement ce qui est tapé. Vide, il remet le dernier numéro.
    private func appelle() {
        guard !nav.tape.isEmpty else { nav.tape = donnees.appels.first { $0.sens == .sortant }?.numero ?? ""; return }
        let n = nav.tape
        tel.appelle(n, ligne: ligne ?? tel.lignePour(n)?.id); nav.tape = ""
    }
    private func surligne(_ x: Recherche.Trouve) -> Text? {
        guard let r = x.lettres else { return nil }
        var s = AttributedString(x.personne.nom)
        let a = s.index(s.startIndex, offsetByCharacters: r.lowerBound), b = s.index(s.startIndex, offsetByCharacters: r.upperBound)
        s[a..<b].foregroundColor = .accentColor
        return Text(s)
    }
}

/// Les douze touches, sur toute la largeur.
struct Pave: View {
    var clair = false
    let tape: (Character) -> Void
    var long: (Character) -> Void = { _ in }
    init(clair: Bool = false, _ tape: @escaping (Character) -> Void, long: @escaping (Character) -> Void = { _ in }) { self.clair = clair; self.tape = tape; self.long = long }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(touches, id: \.0) { c, l in
                Touche(chiffre: c, lettres: l, clair: clair, tape: tape, long: long)
            }
        }
    }
}
private struct Touche: View {
    let chiffre: Character, lettres: String, clair: Bool
    let tape: (Character) -> Void, long: (Character) -> Void
    @State private var longue = false
    var body: some View {
        Button { if longue { longue = false } else { tape(chiffre) } } label: {
            VStack(spacing: -1) { Text(String(chiffre)).font(.system(size: 33)); if !lettres.isEmpty { Text(lettres).font(.system(size: 10, weight: .bold)).kerning(1.2) } }
                .foregroundStyle(clair ? .white : .primary).frame(maxWidth: .infinity).frame(height: 68).contentShape(.capsule)
        }
        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in if chiffre == "0" || chiffre == "1" { longue = true; long(chiffre) } })
        .accessibilityLabel(String(chiffre)).accessibilityIdentifier("\(clair ? "appel-" : "")touche-\(chiffre)")
    }
}
