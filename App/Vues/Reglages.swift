import AVFoundation
import Coeur
import Moteur
import SwiftUI
import UserNotifications

struct PageReglages: View {
    @Environment(Donnees.self) private var donnees
    var body: some View {
        @Bindable var d = donnees
        Form {
            Section("Appels") {
                NavigationLink(value: Page.lignes) { HStack { rang("Mes lignes", nil, "phone.fill", .green); Spacer(); Text("\(donnees.lignes.count)").foregroundStyle(.secondary) } }
                Toggle(isOn: $d.prefs.hd) { rang("Voix HD", "Quand les deux opérateurs savent faire", "waveform", .indigo) }
                Toggle(isOn: $d.prefs.dansTelephone) { rang("Appels dans Téléphone", "Au prochain lancement de l’appli", "clock.arrow.circlepath", .teal) }
            }
            Section("Tranquillité") {
                Toggle(isOn: $d.prefs.demarchage) { rang("Refuser le démarchage", "Les numéros réservés au démarchage en France", "hand.raised.fill", .red) }
                Toggle(isOn: $d.prefs.anonymes) { rang("Refuser les numéros masqués", nil, "person.fill.questionmark", .orange) }
                Toggle(isOn: $d.prefs.masque) { rang("Masquer mon numéro", "Si ton opérateur le permet", "eye.slash.fill", .gray) }
                NavigationLink(value: Page.bloques) { HStack { rang("Numéros bloqués", nil, "nosign", .red); Spacer(); Text("\(donnees.bloques.count)").foregroundStyle(.secondary) } }
            }
            Section("Affichage") {
                HStack { rang("Apparence", nil, "circle.lefthalf.filled", .black); Spacer(); Picker("Apparence", selection: $d.prefs.apparence) { ForEach(Apparence.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(width: 178) }
                Toggle(isOn: $d.prefs.favorisVisibles) { rang("Afficher les favoris", nil, "star.fill", .yellow) }
            }
            Section { NavigationLink(value: Page.diagnostic) { rang("Diagnostic", nil, "stethoscope", .blue) }; Link(destination: URL(string: "https://github.com/kamel934/appli-sip")!) { rang("Code de l’appli", "Libre, licence GPL, avec PJSIP", "chevron.left.forwardslash.chevron.right", .gray) }.tint(.primary) }
        }.navigationTitle("Réglages")
    }
}

struct Bloques: View {
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @State private var n = ""
    var body: some View {
        List {
            Section { HStack { TextField("Numéro à bloquer", text: $n).keyboardType(.phonePad); Button("Bloquer") { donnees.bloque(Numeros.net(n), true); n = "" }.disabled(Numeros.net(n).count < 3) } } footer: { Text("Un numéro bloqué n’a jamais la sonnerie : l’appel est refusé tout de suite.") }
            ForEach(donnees.bloques, id: \.self) { b in HStack { Text(carnet.nom(b, pays: donnees.pays)); Spacer(); Button("Débloquer") { donnees.bloque(b, false) }.buttonStyle(.borderless) } }
        }.navigationTitle("Numéros bloqués").navigationBarTitleDisplayMode(.inline)
    }
}

struct Diagnostic: View {
    @Environment(Telephone.self) private var tel
    @Environment(Donnees.self) private var donnees
    @Environment(Carnet.self) private var carnet
    @Environment(Navigation.self) private var nav
    @State private var notifications = "Vérification…"
    var body: some View {
        List {
            ForEach(tel.enPanne) { l in Section { VStack(alignment: .leading, spacing: 8) { Label("\(l.nom) ne marche pas", systemImage: "exclamationmark.triangle").fontWeight(.semibold).foregroundStyle(.red); Text(tel.etat(l.id) == .refusee ? "L’opérateur refuse ses codes." : tel.etat(l.id) == .barree ? "L’opérateur la refuse sur ce réseau." : "Son serveur ne répond pas.").font(.subheadline).foregroundStyle(.secondary); Button { nav.va(.ligne(l.id)) } label: { Text("Voir et réparer").fontWeight(.semibold).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large) } } }
            Section("Maintenant") {
                etat("Internet", tel.reseau.nom, tel.reseau.ouvert)
                ForEach(donnees.lignes) { l in etat(l.nom, tel.etat(l.id).texte + (tel.etat(l.id) == .prete ? tel.delais[l.id].map { ", \($0) ms" } ?? "" : ""), tel.etat(l.id) == .prete) }
                etat("Micro", Son.microOuvert ? "Autorisé" : "À autoriser", Son.microOuvert); etat("Contacts", carnet.ouvert ? "Autorisés" : "À autoriser", carnet.ouvert); etat("Notifications", notifications, notifications == "Autorisées")
            }
            Section("Journal") { ForEach(tel.journal.prefix(30), id: \.date) { j in HStack(alignment: .firstTextBaseline) { Text(j.date.formatted(.dateTime.hour().minute())).monospacedDigit().foregroundStyle(.secondary); Text(j.texte) }.font(.subheadline) } }
            Section { ShareLink("Envoyer un rapport", item: rapport) } footer: { Text("Le rapport ne contient ni mot de passe, ni numéro entier.") }
        }
        .navigationTitle("Diagnostic").navigationBarTitleDisplayMode(.inline)
        .task { notifications = switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus { case .authorized, .provisional, .ephemeral: "Autorisées"; default: "À autoriser" } }
    }
    private var rapport: String { Rapport.masque(tel.journal.map { "\($0.date.formatted(.iso8601)) \($0.texte)" }.joined(separator: "\n") + "\n\n" + String(Moteur.journal.suffix(60000)), secrets: donnees.lignes.flatMap { [Coffre.lis($0.id.uuidString), Coffre.lis($0.id.uuidString + ".passage"), $0.identifiant, $0.utilisateur, $0.numero] }) }
    private func etat(_ t: String, _ v: String, _ bien: Bool) -> some View { HStack(spacing: 10) { Circle().fill(bien ? .green : .red).frame(width: 8, height: 8); Text(t); Spacer(); Text(v).foregroundStyle(.secondary) } }
}
