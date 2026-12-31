import Coeur
import Foundation
import Observation

nonisolated enum Apparence: String, Codable, CaseIterable, Identifiable { case auto = "Auto", clair = "Clair", sombre = "Sombre"; var id: String { rawValue } }

nonisolated struct Preferences: Codable, Equatable {
    var favorisVisibles = true
    var apparence = Apparence.auto
    var hd = true
    var mobile = true
    var demarchage = true
    var anonymes = false
    var masque = false
    var dansTelephone = true
}
nonisolated struct Favori: Codable, Hashable, Identifiable { var numero: String; var nom: String; var id: String { numero } }
nonisolated struct Renvoi: Codable, Hashable { var actif = false; var vers = "" }

/// Tout ce que l’appli retient, dans un seul fichier protégé par iOS. Les mots de passe n’y sont pas.
@Observable final class Donnees {
    private nonisolated struct Contenu: Codable {
        var lignes: [Ligne] = [], defaut: UUID?, appels: [Appel] = [], notes: [Note] = [], favoris: [Favori] = [], bloques: [String] = [], rappels: [String: Date] = [:], depuis: [String: UUID] = [:], renvois: [String: Renvoi] = [:], prefs = Preferences()
    }
    private var c = Contenu() { didSet { ecris() } }
    @ObservationIgnored private let fichier: URL
    @ObservationIgnored private var ecriture: Task<Void, Never>?

    var lignes: [Ligne] { get { c.lignes } set { c.lignes = newValue } }
    var appels: [Appel] { get { c.appels } set { c.appels = newValue } }
    var notes: [Note] { get { c.notes } set { c.notes = newValue } }
    var favoris: [Favori] { get { c.favoris } set { c.favoris = newValue } }
    var bloques: [String] { get { c.bloques } set { c.bloques = newValue } }
    /// Par clé de numéro.
    var rappels: [String: Date] { get { c.rappels } set { c.rappels = newValue } }
    var depuis: [String: UUID] { get { c.depuis } set { c.depuis = newValue } }
    /// Par « ligne.cas ».
    var renvois: [String: Renvoi] { get { c.renvois } set { c.renvois = newValue } }
    var prefs: Preferences { get { c.prefs } set { c.prefs = newValue } }
    var defaut: Ligne? { c.lignes.first { $0.id == c.defaut } ?? c.lignes.first }
    var pays: String { defaut?.reglages.pays ?? "33" }
    func choisis(_ id: UUID) { c.defaut = id }

    init(fichier: URL? = nil) {
        let dossier = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        self.fichier = fichier ?? dossier.appendingPathComponent("donnees.json")
        if let d = try? Data(contentsOf: self.fichier) {
            if let x = try? JSONDecoder().decode(Contenu.self, from: d) { c = x } else {
                // Illisible : gardé à côté plutôt qu’écrasé.
                try? FileManager.default.copyItem(at: self.fichier, to: self.fichier.appendingPathExtension("illisible-\(Int(Date.now.timeIntervalSince1970))"))
            }
        }
    }
    private func ecris() {
        ecriture?.cancel()
        ecriture = Task { try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { ecrisMaintenant() } }
    }
    func ecrisMaintenant() {
        ecriture?.cancel()
        guard let d = try? JSONEncoder().encode(c) else { return }
        try? d.write(to: fichier, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func ligne(_ id: UUID?) -> Ligne? { c.lignes.first { $0.id == id } }
    func change(_ id: UUID, _ f: (inout Ligne) -> Void) { if let i = c.lignes.firstIndex(where: { $0.id == id }) { f(&c.lignes[i]) } }
    func cle(_ n: String) -> String { Numeros.cle(n, pays: pays) }

    func note(_ a: Appel) { c.appels.insert(a, at: 0); if c.appels.count > 2000 { c.appels.removeLast(c.appels.count - 2000) } }
    func estBloque(_ n: String) -> Bool { let k = cle(n); return c.bloques.contains { cle($0) == k } }
    func bloque(_ n: String, _ oui: Bool) { let k = cle(n); c.bloques.removeAll { cle($0) == k }; if oui { c.bloques.append(n) } }
    func supprime(_ id: UUID) {
        c.lignes.removeAll { $0.id == id }
        c.depuis = c.depuis.filter { $0.value != id }
        c.renvois = c.renvois.filter { !$0.key.hasPrefix(id.uuidString) }
        if c.defaut == id { c.defaut = c.lignes.first?.id }
        Coffre.garde(id.uuidString, ""); Coffre.garde(id.uuidString + ".passage", "")
    }
    static var enregistrements: URL { let u = URL.applicationSupportDirectory.appendingPathComponent("enregistrements"); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
}
