import Coeur
import Foundation
import PJSIP

/// Certains opérateurs donnent comme adresse de retour un nom que seul leur réseau connaît. L’accusé de réception qu’ils attendent pour faire sonner n’arrive alors jamais.
/// On répond donc là d’où vient vraiment le message, comme le font les standards téléphoniques avec ces opérateurs.
enum AdresseInterne {
    nonisolated(unsafe) private static var module: UnsafeMutablePointer<pjsip_module>?

    /// Avant toutes les autres couches de PJSIP, pour qu’elles ne voient que la bonne adresse.
    static func installe() {
        guard module == nil else { return }
        let m = UnsafeMutablePointer<pjsip_module>.allocate(capacity: 1)
        m.initialize(to: pjsip_module())
        m.pointee.name = pj_str(strdup("adresse-interne"))
        m.pointee.id = -1
        m.pointee.priority = Int32(PJSIP_MOD_PRIORITY_TSX_LAYER.rawValue) - 1
        m.pointee.on_rx_response = { r in AdresseInterne.corrige(r); return 0 }
        m.pointee.on_rx_request = { r in AdresseInterne.corrige(r); return 0 }
        module = m
        if pjsip_endpt_register_module(pjsua_get_pjsip_endpt(), m) != 0 { Journal.commun.ajoute("Adresse interne : module refusé\n") }
    }

    private static func corrige(_ r: UnsafeMutablePointer<pjsip_rx_data>?) {
        guard let r, let msg = r.pointee.msg_info.msg, let c = r.pointee.msg_info.cseq else { return }
        // Seulement pour un appel : l’adresse rendue par une inscription est la nôtre.
        guard c.pointee.method.id == PJSIP_INVITE_METHOD || c.pointee.method.name.texte == "UPDATE" else { return }
        if msg.pointee.type == PJSIP_RESPONSE_MSG, !(101..<300).contains(Int(msg.pointee.line.status.code)) { return }
        // Avec une route indiquée, PJSIP passe déjà par le serveur.
        guard pjsip_msg_find_hdr(msg, PJSIP_H_RECORD_ROUTE, nil) == nil, let h = pjsip_msg_find_hdr(msg, PJSIP_H_CONTACT, nil),
              case let k = h.assumingMemoryBound(to: pjsip_contact_hdr.self).pointee, k.star == 0, let uri = k.uri,
              let genre = pjsip_uri_get_scheme(uri)?.pointee.texte.lowercased(), genre == "sip" || genre == "sips", let u = pjsip_uri_get_uri(uri) else { return }
        let sip = u.assumingMemoryBound(to: pjsip_sip_uri.self), hote = sip.pointee.host.texte
        let source = withUnsafeBytes(of: r.pointee.pkt_info.src_name) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        guard !source.isEmpty, Chemins.adresseInterne(hote, source: source) else { return }
        pj_strdup2(r.pointee.tp_info.pool, &sip.pointee.host, source)
        sip.pointee.port = Int32(r.pointee.pkt_info.src_port)
        sip.pointee.maddr_param.slen = 0
        if sip.pointee.transport_param.slen == 0, let n = r.pointee.tp_info.transport?.pointee.type_name { let t = String(cString: n).lowercased(); if t.hasPrefix("tcp") || t.hasPrefix("tls") { pj_strdup2(r.pointee.tp_info.pool, &sip.pointee.transport_param, String(t.prefix(3))) } }
        Journal.commun.ajoute("Adresse de retour interne remplacée par celle du serveur\n")
    }
}
