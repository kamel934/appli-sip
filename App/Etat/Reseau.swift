import Foundation
import Network
import Observation

/// Dit si l’iPhone a internet, et par où.
@Observable final class Reseau {
    private(set) var ouvert = true
    private(set) var mobile = false
    /// Change à chaque passage d’un réseau à l’autre.
    private(set) var passage = 0
    @ObservationIgnored private let veille = NWPathMonitor()
    @ObservationIgnored private var dernier = ""

    init(coupe: Bool = false) {
        if coupe { ouvert = false; return }
        veille.pathUpdateHandler = { [weak self] p in
            let ouvert = p.status == .satisfied, mobile = p.usesInterfaceType(.cellular) && !p.usesInterfaceType(.wifi) && !p.usesInterfaceType(.wiredEthernet)
            let trace = "\(ouvert) \(p.availableInterfaces.first?.name ?? "") \(p.supportsIPv4) \(p.supportsIPv6)"
            Task { @MainActor in self?.note(ouvert, mobile, trace) }
        }
        veille.start(queue: DispatchQueue(label: "reseau"))
    }
    private func note(_ o: Bool, _ m: Bool, _ trace: String) {
        ouvert = o; mobile = m
        if trace != dernier { dernier = trace; passage += 1 }
    }
    var nom: String { !ouvert ? "Coupé" : mobile ? "4G ou 5G" : "Wi-Fi" }
}
