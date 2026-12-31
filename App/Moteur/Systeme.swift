import AVFoundation
import Coeur
import LiveCommunicationKit
import UIKit

/// L’écran d’appel d’iOS : la sonnerie, l’écran verrouillé, le Bluetooth, la liste de Téléphone. S’il refuse, l’appli se débrouille seule.
final class Systeme: NSObject {
    enum Demande { case demarre(UUID), repond(UUID), termine(UUID), muet(UUID, Bool), attente(UUID, Bool), touches(UUID, String) }

    /// Rend faux quand la demande ne peut pas être suivie.
    var fais: (Demande) -> Bool = { _ in false }
    var parole: (Bool) -> Void = { _ in }
    var toutCoupe: () -> Void = {}
    private var m: ConversationManager?
    /// Les conversations qu’iOS connaît.
    private var connues: Set<UUID> = []

    func ouvre(dansTelephone: Bool) {
        guard ProcessInfo.processInfo.environment["SANS_SYSTEME"] == nil else { return }
        m?.invalidate()
        let x = ConversationManager(configuration: .init(ringtoneName: nil, iconTemplateImageData: UIImage(named: "Appel")?.pngData(), maximumConversationGroups: 2, maximumConversationsPerConversationGroup: 1, includesConversationInRecents: dansTelephone, supportsVideo: false, supportedHandleTypes: [.phoneNumber, .generic]))
        x.delegate = self
        m = x
    }
    func connait(_ id: UUID) -> Bool { connues.contains(id) }

    private func poignee(_ numero: String, _ nom: String) -> Handle {
        let n = Numeros.complet(numero)
        return Handle(type: n == nil ? .generic : .phoneNumber, value: n ?? (Numeros.estMasque(numero) ? "Numéro masqué" : numero), displayName: nom)
    }
    /// Demande à iOS de lancer l’appel : c’est lui qui rappelle ensuite `fais(.demarre)`.
    func demarre(_ id: UUID, _ numero: String, _ nom: String) async -> Bool {
        guard let g = m else { return false }
        // Apple n’a pas marqué ces objets comme partageables, mais prévoit qu’on les appelle ainsi.
        nonisolated(unsafe) let k = g
        nonisolated(unsafe) let a = [StartConversationAction(conversationUUID: id, handles: [poignee(numero, nom)], isVideo: false)]
        connues.insert(id)
        do { try await k.perform(a); return true } catch { connues.remove(id); return false }
    }
    func sonne(_ id: UUID, _ numero: String, _ nom: String) async -> Bool {
        guard let g = m else { return false }
        nonisolated(unsafe) let k = g
        nonisolated(unsafe) let u = Conversation.Update(members: [poignee(numero, nom)], capabilities: [.pausing, .playingTones])
        do { try await k.reportNewIncomingConversation(uuid: id, update: u); connues.insert(id); return true } catch { return false }
    }
    /// Ce que l’on fait dans l’appli, iOS doit l’apprendre ; s’il ne suit pas l’appel, on le fait directement.
    func demande(_ d: Demande) {
        let (id, action): (UUID, ConversationAction) = switch d {
        case let .demarre(i): (i, StartConversationAction(conversationUUID: i, handles: [], isVideo: false))
        case let .repond(i): (i, JoinConversationAction(conversationUUID: i))
        case let .termine(i): (i, EndConversationAction(conversationUUID: i))
        case let .muet(i, o): (i, MuteConversationAction(conversationUUID: i, isMuted: o))
        case let .attente(i, o): (i, PauseConversationAction(conversationUUID: i, isPaused: o))
        case let .touches(i, t): (i, PlayToneAction(conversationUUID: i, digits: t, tone: .single))
        }
        guard let g = m, connues.contains(id) else { _ = fais(d); return }
        nonisolated(unsafe) let k = g
        nonisolated(unsafe) let a = [action]
        Task { do { try await k.perform(a) } catch { _ = fais(d) } }
    }

    private func raconte(_ id: UUID, _ e: Conversation.Event) {
        guard let m, let c = m.conversations.first(where: { $0.uuid == id }) else { return }
        m.reportConversationEvent(e, for: c)
    }
    func seConnecte(_ id: UUID) { raconte(id, .conversationStartedConnecting(.now)) }
    func parle(_ id: UUID) { raconte(id, .conversationConnected(.now)); raconte(id, .conversationUpdated(.init(capabilities: [.pausing, .playingTones]))) }
    func fini(_ id: UUID, _ pourquoi: Conversation.EndedReason) { raconte(id, .conversationEnded(.now, pourquoi)); connues.remove(id) }
}

extension Systeme: ConversationManagerDelegate {
    nonisolated func conversationManagerDidBegin(_ manager: ConversationManager) {}
    nonisolated func conversationManagerDidReset(_ manager: ConversationManager) { Task { @MainActor in connues = []; toutCoupe() } }
    nonisolated func conversationManager(_ manager: ConversationManager, conversationChanged conversation: Conversation) {}
    nonisolated func conversationManager(_ manager: ConversationManager, didActivate audioSession: AVAudioSession) { Task { @MainActor in parole(true) } }
    nonisolated func conversationManager(_ manager: ConversationManager, didDeactivate audioSession: AVAudioSession) { Task { @MainActor in parole(false) } }
    nonisolated func conversationManager(_ manager: ConversationManager, timedOutPerforming action: ConversationAction) {}
    nonisolated func conversationManager(_ manager: ConversationManager, perform action: ConversationAction) {
        nonisolated(unsafe) let a = action
        Task { @MainActor in suis(a) }
    }
    private func suis(_ a: ConversationAction) {
        let id = a.conversationUUID
        switch a {
        case let x as StartConversationAction: if fais(.demarre(id)) { x.fulfill(dateStarted: .now) } else { x.fail() }
        case let x as JoinConversationAction: if fais(.repond(id)) { x.fulfill(dateConnected: .now) } else { x.fail() }
        case let x as EndConversationAction: _ = fais(.termine(id)); connues.remove(id); x.fulfill(dateEnded: .now)
        case let x as MuteConversationAction: if fais(.muet(id, x.isMuted)) { x.fulfill() } else { x.fail() }
        case let x as PauseConversationAction: if fais(.attente(id, x.isPaused)) { x.fulfill() } else { x.fail() }
        case let x as PlayToneAction: if fais(.touches(id, x.digits)) { x.fulfill() } else { x.fail() }
        default: a.fail()
        }
    }
}
