import Coeur
import Contacts
import Observation

/// Les contacts de l’iPhone. L’appli les lit, et n’en écrit que lorsqu’on le demande.
@Observable final class Carnet {
    private(set) var gens: [Personne] = []
    private(set) var acces = CNContactStore.authorizationStatus(for: .contacts)
    @ObservationIgnored private var parCle: [String: Personne] = [:]
    @ObservationIgnored private let demo: Bool
    @ObservationIgnored private var veille: Task<Void, Never>?

    init(demo: [Personne]? = nil) {
        self.demo = demo != nil
        if let demo { range(demo); acces = .authorized; return }
        veille = Task { [weak self] in for await _ in NotificationCenter.default.notifications(named: .CNContactStoreDidChange).map({ _ in () }) { await self?.lis() } }
    }
    var ouvert: Bool { acces == .authorized || acces == .limited }

    func demande() async {
        guard !demo else { return }
        _ = try? await CNContactStore().requestAccess(for: .contacts)
        await lis()
    }
    func lis() async {
        guard !demo else { return }
        acces = CNContactStore.authorizationStatus(for: .contacts)
        guard ouvert else { return }
        range(await Task.detached(priority: .userInitiated) { Self.tous() }.value)
    }
    private func range(_ l: [Personne]) {
        gens = l.sorted { $0.nom.localizedStandardCompare($1.nom) == .orderedAscending }
        parCle = [:]
        for p in gens { for n in p.numeros { let k = Numeros.cle(n.valeur); if parCle[k] == nil { parCle[k] = p } } }
    }
    nonisolated private static func tous() -> [Personne] {
        let q = CNContactFetchRequest(keysToFetch: [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactNicknameKey, CNContactOrganizationNameKey, CNContactJobTitleKey, CNContactTypeKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor])
        var l: [Personne] = []
        try? CNContactStore().enumerateContacts(with: q) { c, _ in
            let nums = c.phoneNumbers.map { Numero($0.label.map { CNLabeledValue<CNPhoneNumber>.localizedString(forLabel: $0).capitalized } ?? "Numéro", $0.value.stringValue) }
            guard !nums.isEmpty else { return }
            let nom = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " "), societe = nom.isEmpty || c.contactType == .organization
            let affiche = nom.isEmpty ? (c.organizationName.isEmpty ? c.nickname : c.organizationName) : nom
            l.append(Personne(id: c.identifier, nom: affiche.isEmpty ? nums[0].valeur : affiche, detail: societe ? "" : [c.jobTitle, c.organizationName].filter { !$0.isEmpty }.joined(separator: ", "), societe: societe, numeros: nums))
        }
        return l
    }

    func qui(_ numero: String) -> Personne? { parCle[Numeros.cle(numero)] }
    func nom(_ numero: String, sinon: String = "", pays: String = "33") -> String {
        if let p = qui(numero) { return p.nom }
        if Numeros.estMasque(numero) { return "Numéro masqué" }
        return sinon.isEmpty ? Numeros.joli(numero, pays: pays) : sinon
    }

    func enregistre(_ p: Personne?, nom: String, numero: String) async -> Bool {
        guard !demo else {
            var l = gens.filter { $0.id != p?.id }
            l.append(Personne(id: p?.id ?? UUID().uuidString, nom: nom, detail: p?.detail ?? "", societe: p?.societe ?? false, numeros: [Numero(p?.numeros.first?.type ?? "Mobile", numero)] + (p?.numeros.dropFirst() ?? [])))
            range(l); return true
        }
        if !ouvert { await demande() }
        guard ouvert else { return false }
        let id = p?.id, premier = p?.numeros.first?.valeur, societe = p?.societe ?? false
        let bien = await Task.detached { () -> Bool in
            let s = CNContactStore(), r = CNSaveRequest(), cles = [CNContactGivenNameKey, CNContactFamilyNameKey, CNContactOrganizationNameKey, CNContactPhoneNumbersKey] as [CNKeyDescriptor]
            let c: CNMutableContact
            if let id { guard let x = try? s.unifiedContact(withIdentifier: id, keysToFetch: cles).mutableCopy() as? CNMutableContact else { return false }; c = x } else { c = CNMutableContact() }
            if societe { c.organizationName = nom } else { let m = nom.split(separator: " ", maxSplits: 1); c.givenName = String(m.first ?? ""); c.familyName = m.count > 1 ? String(m[1]) : "" }
            let v = CNPhoneNumber(stringValue: numero)
            if let i = c.phoneNumbers.firstIndex(where: { $0.value.stringValue == premier }) { c.phoneNumbers[i] = c.phoneNumbers[i].settingValue(v) } else { c.phoneNumbers.append(CNLabeledValue(label: CNLabelPhoneNumberMobile, value: v)) }
            if id == nil { r.add(c, toContainerWithIdentifier: nil) } else { r.update(c) }
            return (try? s.execute(r)) != nil
        }.value
        await lis()
        return bien
    }
}
