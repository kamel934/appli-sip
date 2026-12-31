import Coeur
import SwiftUI

extension Color {
    init(_ h: UInt32) { self.init(red: Double(h >> 16 & 255) / 255, green: Double(h >> 8 & 255) / 255, blue: Double(h & 255) / 255) }
    static let vertAppel = Color(0x17833B)
    static let rougeAppel = Color(0xDC281E)
}

/// Une couleur par personne : la base, deux reflets, puis le fond et les deux lueurs de l’écran d’appel.
struct Teinte {
    let base: Color, haut: Color, bas: Color, fond: Color, lueur: Color, lueur2: Color
    init(_ c: [UInt32]) { base = Color(c[0]); haut = Color(c[1]); bas = Color(c[2]); fond = Color(c[3]); lueur = Color(c[4]); lueur2 = Color(c[5]) }

    static let bleu = Teinte([0x0F5FC4, 0x5FE3D3, 0xFF7AB8, 0x081C46, 0x2473E6, 0x46D3D8])
    static let mauve = Teinte([0x8A34CF, 0xFF9FD2, 0xFF7F93, 0x22093F, 0x8E3BDB, 0xFF7FB2])
    static let orange = Teinte([0xA8490C, 0xFFD361, 0xFF9047, 0x2C0F04, 0xC75E14, 0xFFC24D])
    static let vert = Teinte([0x0A6C4B, 0xB5EB6A, 0x37D6B0, 0x04231D, 0x118A5F, 0x9BE06A])
    static let ardoise = Teinte([0x4C6176, 0xC3D5E4, 0x8FB3CB, 0x10181F, 0x5B7389, 0xA9C1D3])
    static let connexion = Teinte([0x0F3F9E, 0x46C9F5, 0x3FE0CF, 0x071C4C, 0x3C7DFF, 0x3FE0CF])
    static let gens: [Teinte] = [
        bleu, Teinte([0xC2323F, 0xFFB45E, 0xFF6FA0, 0x300A19, 0xD43A4A, 0xFF8A4A]), Teinte([0x3437B8, 0x56C8FF, 0x9A7BFF, 0x11113F, 0x4A50E0, 0x56C8FF]), vert, mauve, orange,
        Teinte([0x0B6E86, 0x8CECF2, 0x5FD6B4, 0x04222E, 0x1590AA, 0x6AE6C8]), Teinte([0x7A5A34, 0xF2D6A4, 0xDDB27A, 0x22170A, 0x9A7444, 0xF0CE92]), Teinte([0x0A6B58, 0x8FE0A6, 0x45C9B2, 0x04231F, 0x13937A, 0x8FE0A6]),
        Teinte([0xB42D78, 0xFFC1DD, 0xFF9BC4, 0x320A22, 0xCF3F8D, 0xFFA6CF]), Teinte([0x6446BE, 0xD3C2FF, 0xA98CF5, 0x180E38, 0x7A58DC, 0xC0A8FF]),
    ]
    /// Toujours la même pour le même nom.
    static func pour(_ t: String) -> Teinte { gens[Int(t.unicodeScalars.reduce(UInt32(7)) { ($0 &* 31) &+ $1.value } % UInt32(gens.count))] }
    static func ligne(_ i: Icone) -> Teinte { switch i { case .maison: bleu; case .bureau: mauve; case .atelier: orange; case .mobile: vert } }
}

/// Le rond de couleur d’une personne, d’une société ou d’une ligne.
struct Pastille: View {
    let teinte: Teinte
    var texte = ""
    var image: String?
    var taille: CGFloat = 40

    init(ligne: Ligne, taille: CGFloat = 40) { teinte = .ligne(ligne.icone); image = ligne.icone.rawValue + (ligne.icone == .mobile ? "" : ".fill"); self.taille = taille }
    init(nom: String, personne: Personne?, numero: String = "", refuse: Bool = false, taille: CGFloat = 40) {
        self.taille = taille
        if refuse, personne == nil { teinte = .ardoise; image = "hand.raised.fill" } else if let p = personne { teinte = .pour(p.nom); texte = p.societe ? "" : p.initiales; image = p.societe || p.initiales.isEmpty ? (p.societe ? "building.2.fill" : "person.fill") : nil } else { teinte = .ardoise; image = Numeros.estMasque(numero) ? "eye.slash.fill" : "person.fill" }
    }
    var body: some View {
        Circle().fill(teinte.base)
            .overlay { RadialGradient(colors: [teinte.haut.opacity(0.9), teinte.haut.opacity(0)], center: UnitPoint(x: 0.92, y: 0.04), startRadius: 0, endRadius: taille * 0.62) }
            .overlay { RadialGradient(colors: [teinte.bas.opacity(0.75), teinte.bas.opacity(0)], center: UnitPoint(x: 0.08, y: 1), startRadius: 0, endRadius: taille * 0.52) }
            .overlay { if let image { Image(systemName: image).font(.system(size: taille * 0.4, weight: .semibold)) } else { Text(texte).font(.system(size: taille * 0.37, weight: .semibold)) } }
            .foregroundStyle(.white).clipShape(.circle)
            .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.7) }
            .frame(width: taille, height: taille).accessibilityHidden(true)
    }
}

/// Le fond sombre et coloré de l’écran d’appel et de la connexion.
struct FondAppel: View {
    let teinte: Teinte
    var body: some View {
        GeometryReader { g in
            let l = g.size.width, h = g.size.height
            ZStack {
                teinte.fond
                RadialGradient(colors: [teinte.lueur, teinte.lueur.opacity(0)], center: UnitPoint(x: 0.6, y: 0.1), startRadius: 0, endRadius: h * 0.42)
                RadialGradient(colors: [teinte.lueur2.opacity(0.42), teinte.lueur2.opacity(0)], center: UnitPoint(x: 1, y: 0.42), startRadius: 0, endRadius: l * 0.62)
                RadialGradient(colors: [teinte.lueur.opacity(0.6), teinte.lueur.opacity(0)], center: UnitPoint(x: 0.02, y: 0.66), startRadius: 0, endRadius: l * 0.6)
            }
        }.ignoresSafeArea()
    }
}

/// L’icône carrée devant une ligne de réglage, comme dans Réglages d’iOS.
struct Carre: View {
    let image: String, couleur: Color
    init(_ image: String, _ couleur: Color) { self.image = image; self.couleur = couleur }
    var body: some View { Image(systemName: image).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).frame(width: 28, height: 28).background(couleur.gradient, in: .rect(cornerRadius: 7)).accessibilityHidden(true) }
}

struct Voyant: View {
    let etat: EtatLigne
    var couleur: Color { switch etat { case .prete: .green; case .connexion: .orange; case .coupee: .gray; case .refusee, .barree, .panne: .red } }
    var body: some View { Circle().fill(couleur).frame(width: 8, height: 8).accessibilityHidden(true) }
}
extension EtatLigne {
    var texte: String { switch self { case .prete: "Prête"; case .connexion: "Connexion…"; case .coupee: "En pause"; case .refusee: "Codes refusés"; case .barree: "Connexion refusée"; case .panne: "Hors ligne" } }
}

func quand(_ d: Date) -> String {
    let c = Calendar.current
    if c.isDateInToday(d) || c.isDateInYesterday(d) { return d.formatted(.dateTime.hour().minute()) }
    if let n = c.dateComponents([.day], from: d, to: .now).day, n >= 0, n < 6 { return d.formatted(.dateTime.weekday(.wide)).capitalized }
    return d.formatted(.dateTime.day().month(.abbreviated))
}

/// Un serveur de l’opérateur et son délai.
struct RangServeur: View {
    let s: DelaiServeur, choisi: Bool
    var body: some View {
        HStack(spacing: 10) {
            Text(s.nom).lineLimit(1).truncationMode(.middle)
            if choisi { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.vertAppel).accessibilityLabel("Utilisé") }
            Spacer(minLength: 8)
            if let d = s.delai { Text("\(d) ms").fontWeight(.semibold).monospacedDigit().contentTransition(.numericText()) } else if s.muet { Text(choisi ? "Connecté" : "Pas de réponse").opacity(0.7) } else { ProgressView().controlSize(.small) }
        }.animation(.default, value: s)
    }
}
