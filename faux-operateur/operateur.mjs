// Un faux opérateur téléphonique, pour essayer l'appli sans aucun vrai compte. Il inscrit, appelle, répond, met en attente, transfère, et renvoie la voix en écho.
// node operateur.mjs [port SIP] [port de commande] [clé.pem certificat.pem]
import dgram from 'node:dgram'; import net from 'node:net'; import tls from 'node:tls'; import http from 'node:http'; import { readFileSync } from 'node:fs'; import { createHash, randomBytes } from 'node:crypto';
const PORT = +(process.argv[2] || 5070), COMMANDE = +(process.argv[3] || 5080), [, , , , CLE, CERT] = process.argv, HOTE = '127.0.0.1', DOMAINE = 'operateur.test';
const md5 = t => createHash('md5').update(t).digest('hex'), jeton = () => randomBytes(6).toString('hex');
// L'identifiant n'est pas toujours l'adresse de la ligne.
const comptes = { 1001: ['1001', 'secret1'], 1002: ['1002', 'secret2'], '+33199005206': ['NDI0199005206.ABC.THD@operateur.test', 'exemple123'] };
const inscrits = {}, dialogues = {}, journal = [], note = (quoi, plus = {}) => { journal.push({ quand: Date.now(), quoi, ...plus }); };

function lis(t) {
  const [tete, ...corps] = t.split('\r\n\r\n'), [premiere, ...l] = tete.split('\r\n'), e = {};
  const courts = { v: 'via', f: 'from', t: 'to', i: 'call-id', m: 'contact', l: 'content-length', c: 'content-type', r: 'refer-to', o: 'event', k: 'supported' };
  for (const x of l) { const i = x.indexOf(':'); let k = x.slice(0, i).trim().toLowerCase(); k = courts[k] || k; (e[k] ||= []).push(x.slice(i + 1).trim()); }
  const m = premiere.split(' '); return { reponse: m[0] === 'SIP/2.0' ? +m[1] : 0, methode: m[0] === 'SIP/2.0' ? (e.cseq?.[0] || '').split(' ')[1] : m[0], uri: m[1], e, corps: corps.join('\r\n\r\n') };
}
const qui = a => decodeURIComponent((/sips?:([^@;>]+)@/.exec(a) || /tel:([^;>]+)/.exec(a) || ['', ''])[1]), etiquette = a => (/;tag=([^;>\s]+)/.exec(a) || [])[1], adresse = a => (/<([^>]+)>/.exec(a) || ['', a.split(';')[0]])[1];

function repond(q, voie, code, raison, plus = [], corps = '') {
  const via = [...q.e.via]; via[0] = via[0].replace(/;rport(?!=)/, `;received=${voie.ip};rport=${voie.port}`);
  let vers = q.e.to[0]; if (code > 100 && !etiquette(vers)) vers += `;tag=${q.tag ||= jeton()}`;
  voie.envoie([`SIP/2.0 ${code} ${raison}`, ...via.map(v => 'Via: ' + v), ...(q.e['record-route'] || []).map(v => 'Record-Route: ' + v), 'From: ' + q.e.from[0], 'To: ' + vers, 'Call-ID: ' + q.e['call-id'][0], 'CSeq: ' + q.e.cseq[0], ...plus, 'Content-Length: ' + Buffer.byteLength(corps), '', corps].join('\r\n'));
}
function identifie(q, voie, compte) {
  const mandataire = q.methode !== 'REGISTER', a = q.e[mandataire ? 'proxy-authorization' : 'authorization']?.[0];
  if (a) {
    const p = Object.fromEntries([...a.matchAll(/(\w+)="?([^",]+)"?/g)].map(m => [m[1], m[2]])), c = comptes[compte];
    if (c && p.username === c[0]) { const h1 = md5(`${c[0]}:${p.realm}:${c[1]}`), h2 = md5(`${q.methode}:${p.uri}`); if (p.response === (p.qop ? md5(`${h1}:${p.nonce}:${p.nc}:${p.cnonce}:${p.qop}:${h2}`) : md5(`${h1}:${p.nonce}:${h2}`))) return true; }
    note('codes refusés', { compte }); repond(q, voie, 403, 'Forbidden'); return false;
  }
  repond(q, voie, mandataire ? 407 : 401, 'Unauthorized', [`${mandataire ? 'Proxy' : 'WWW'}-Authenticate: Digest realm="${DOMAINE}", nonce="${jeton()}", algorithm=MD5, qop="auth"`]); return false;
}

// ---------- « Sous quelle adresse me vois-tu ? » L'appli le demande avant d'annoncer où envoyer la voix.
const demandes = new Set(), miroir = dgram.createSocket('udp4');
miroir.on('message', (m, r) => {
  if (m.length < 20 || m.readUInt16BE(0) !== 1) return; demandes.add(r.port);
  const ip = r.address.split('.').map(Number), b = Buffer.alloc(44); b.writeUInt16BE(0x101, 0); b.writeUInt16BE(24, 2); m.copy(b, 4, 4, 20);
  b.writeUInt16BE(1, 20); b.writeUInt16BE(8, 22); b[25] = 1; b.writeUInt16BE(r.port, 26); ip.forEach((x, i) => { b[28 + i] = x; });
  b.writeUInt16BE(32, 32); b.writeUInt16BE(8, 34); b[37] = 1; b.writeUInt16BE(r.port ^ 0x2112, 38); ip.forEach((x, i) => { b[40 + i] = x ^ [0x21, 0x12, 0xa4, 0x42][i]; });
  miroir.send(b, r.port, r.address);
});
miroir.bind(PORT + 9, HOTE);

// ---------- La voix : ce qui arrive repart, et les touches sont notées.
function voix(d) {
  const s = dgram.createSocket(d.voie.v6 ? 'udp6' : 'udp4'); d.voix = s; d.recus = 0; let derniere = -1;
  s.on('message', (m, r) => { if (m.length < 12) return; d.recus++; const type = m[1] & 127; if (type >= 96 && m.length === 16 && type === d.touches) { const h = m.readUInt32BE(4); if (h !== derniere) { derniere = h; note('touche', { appel: d.numero, touche: '0123456789*#ABCD'[m[12]], par: 'rtp' }); } return; } if (!d.attente) s.send(m, r.port, r.address); });
  return new Promise(ok => s.bind(0, d.voie.v6 ? '::1' : HOTE, () => ok(s.address().port)));
}
const CODECS = { opus: '48000/2', G722: '8000', PCMA: '8000', PCMU: '8000' };
function sdp(d, offre, sens = 'sendrecv') {
  const audio = offre?.split(/\r?\nm=/)[1] || '', types = audio.split('\r\n')[0].split(' ').slice(3), noms = Object.fromEntries([...audio.matchAll(/a=rtpmap:(\d+) ([^\r\n]+)/g)].map(m => [m[1], m[2]])), statiques = { 0: 'PCMU/8000', 8: 'PCMA/8000', 9: 'G722/8000' };
  const choisi = offre ? types.find(t => /^(opus|G722|PCMA|PCMU)\//i.test(noms[t] || statiques[t] || '')) : '8', touches = offre ? types.find(t => /telephone-event\/8000/.test(noms[t] || '')) || types.find(t => /telephone-event/.test(noms[t] || '')) : '101';
  d.touches = +touches; d.codec = noms[choisi] || statiques[choisi];
  return ['v=0', `o=- ${d.version = (d.version || 1) + 1} ${d.version} IN ${ou(d.voie)}`, 's=-', `c=IN ${ou(d.voie)}`, 't=0 0', `m=audio ${d.port} RTP/AVP ${choisi}${touches ? ' ' + touches : ''}`, `a=rtpmap:${choisi} ${d.codec}`, ...(touches ? [`a=rtpmap:${touches} ${noms[touches] || 'telephone-event/8000'}`, `a=fmtp:${touches} 0-16`] : []), 'a=' + sens, ''].join('\r\n');
}
const TEXTE = ['Content-Type: application/sdp'], contact = v => `Contact: <sip:operateur@${v.v6 ? '[::1]' : HOTE}:${v.local}${v.nom === 'udp' ? '' : ';transport=' + v.nom}>`;

const INTERNE = 'Contact: <sip:interne-7@pcgw-1.interne.operateur.invalid:5062;x-afi=105>';
const ou = v => v.v6 ? 'IP6 ::1' : 'IP4 ' + HOTE;

// ---------- Ce que l'opérateur demande lui-même dans un appel en cours.
function demande(d, methode, plus = [], corps = '', cseq) {
  d.cseq = cseq || (d.cseq || 100) + 1;
  d.voie.envoie([`${methode} ${d.cible} SIP/2.0`, `Via: SIP/2.0/${d.voie.nom.toUpperCase()} ${d.voie.v6 ? '[::1]' : HOTE}:${d.voie.local};rport;branch=z9hG4bK${methode === 'ACK' && d.branche ? jeton() : d.branche2 = jeton()}`, 'Max-Forwards: 70', 'From: ' + d.moi, 'To: ' + d.lui, 'Call-ID: ' + d.id, `CSeq: ${d.cseq} ${methode}`, contact(d.voie), ...plus, 'Content-Length: ' + Buffer.byteLength(corps), '', corps].join('\r\n'));
}
function finit(d) { d.voix?.close(); d.voix = null; delete dialogues[d.id]; note('fin', { numero: d.numero, paquets: d.recus || 0 }); }

async function recoit(texte, voie) {
  if (!texte.trim()) return;
  const q = lis(texte), id = q.e['call-id']?.[0], d = dialogues[id]; if (!id) return;
  if (q.reponse) {
    // Nos propres appels vers l'appli.
    if (!d || q.methode !== 'INVITE') return;
    if (q.reponse >= 180 && q.reponse < 200) return note('ça sonne', { numero: d.numero });
    if (q.reponse >= 200 && !d.fini) {
      d.lui = q.e.to[0]; const n = +q.e.cseq[0].split(' ')[0];
      if (q.reponse < 300) { d.cible = adresse(q.e.contact[0]); d.branche = 1; const avant = d.cseq; demande(d, 'ACK', [], '', n); d.cseq = avant; if (!d.decroche) { d.decroche = true; note('décroché', { numero: d.numero, codec: d.codec }); } }
      else { d.fini = true; d.voie.envoie([`ACK ${d.cible} SIP/2.0`, 'Via: ' + q.e.via[0].replace(/;(received|rport)=[^;]+/g, ''), 'Max-Forwards: 70', 'From: ' + d.moi, 'To: ' + d.lui, 'Call-ID: ' + id, `CSeq: ${n} ACK`, 'Content-Length: 0', '', ''].join('\r\n')); note('refusé', { numero: d.numero, code: q.reponse }); finit(d); }
    }
    return;
  }
  if (voie.difficile && q.methode === 'OPTIONS') return;
  if (voie.difficile && !voie.v6) return repond(q, voie, 403, 'Forbidden', ['Warning: 399 porte.operateur.test "CLF interrogation failure"']);
  switch (q.methode) {
    case 'OPTIONS': return repond(q, voie, 200, 'OK', ['Accept: application/sdp']);
    case 'REGISTER': {
      const compte = qui(q.e.to[0]); if (!comptes[compte] || (compte[0] === '+' && !/@(ims\.)?operateur\.test/.test(q.e.to[0]))) return repond(q, voie, 404, 'Not Found'); if (!identifie(q, voie, compte)) return;
      const c = q.e.contact?.[0] || '', duree = +((/;expires=(\d+)/.exec(c) || [])[1] ?? q.e.expires?.[0] ?? 300);
      if (duree === 0) { delete inscrits[compte]; note('désinscrit', { compte }); return repond(q, voie, 200, 'OK'); }
      inscrits[compte] = { contact: adresse(c), voie }; note('inscrit', { compte, par: voie.nom, appli: q.e['user-agent']?.[0] });
      return repond(q, voie, 200, 'OK', [`Contact: <${adresse(c)}>;expires=${duree}`]);
    }
    case 'SUBSCRIBE': {
      repond(q, voie, 200, 'OK', ['Expires: 300', contact(voie)]); const compte = qui(q.e.to[0]), corps = `Messages-Waiting: yes\r\nMessage-Account: sip:*97@${DOMAINE}\r\nVoice-Message: 2/5 (0/0)\r\n`;
      return demande({ voie, cible: adresse(q.e.contact[0]), moi: q.e.to[0] + (etiquette(q.e.to[0]) ? '' : ';tag=' + q.tag), lui: q.e.from[0], id, numero: compte }, 'NOTIFY', ['Event: message-summary', 'Subscription-State: active;expires=300', 'Content-Type: application/simple-message-summary'], corps);
    }
    case 'INVITE': {
      if (d) { const sens = /a=(sendonly|inactive)/.test(q.corps) ? 'recvonly' : 'sendrecv'; d.attente = sens !== 'sendrecv'; note(d.attente ? 'attente' : 'reprise', { numero: d.numero }); return repond(q, voie, 200, 'OK', [...TEXTE, contact(voie)], sdp(d, q.corps, sens)); }
      const compte = qui(q.e.from[0]), numero = qui(q.uri), prive = /id/.test(q.e.privacy?.[0] || ''), vrai = prive ? qui(q.e['p-preferred-identity']?.[0] || '') : compte;
      if (!identifie(q, voie, vrai)) return;
      repond(q, voie, 100, 'Trying'); note('appel', { de: compte, vers: numero, masque: prive, parStun: demandes.has(+(/m=audio (\d+)/.exec(q.corps) || [])[1]), codecs: [...q.corps.matchAll(/a=rtpmap:\d+ ([^/\r\n]+)/g)].map(m => m[1]) });
      const non = { '0199000002': [486, 'Busy Here'], '0199000003': [403, 'Forbidden'], '0199000004': [404, 'Not Found'], '0199000006': [404, 'Not Found'] }[numero];
      if (non) return setTimeout(() => repond(q, voie, ...non), 150);
      // Comme les grands réseaux : il attend un accusé de réception avant de faire sonner, et donne une adresse de retour que lui seul connaît.
      const interne = numero === '0199000007', annonce = numero === '0199000008', ici = interne ? INTERNE : contact(voie);
      const n = dialogues[id] = { id, numero, voie, q, ici, moi: '', lui: q.e.from[0], cible: adresse(q.e.contact[0]) }; n.port = await voix(n);
      if (interne || annonce) {
        n.moi = q.e.to[0] + ';tag=' + (q.tag ||= jeton()); note('en cours', { numero }); repond(q, voie, 183, 'Session Progress', [...(interne ? ['Require: 100rel', 'RSeq: 1'] : []), ...TEXTE, ici], sdp(n, q.corps));
        setTimeout(() => { if (dialogues[id] !== n || n.accuse) return; note('abandon', { numero }); repond(q, voie, ...(interne ? [500, 'Server Internal Error'] : [480, 'Temporarily Unavailable'])); finit(n); }, 5000); return;
      }
      setTimeout(() => { if (dialogues[id] !== n) return; n.moi = q.e.to[0] + ';tag=' + (q.tag ||= jeton()); repond(q, voie, 180, 'Ringing', [contact(voie)]); }, 100);
      if (numero !== '0199000005') setTimeout(() => { if (dialogues[id] !== n) return; n.decroche = true; repond(q, voie, 200, 'OK', [...TEXTE, contact(voie)], sdp(n, q.corps)); note('décroché', { numero, codec: n.codec }); if (numero.startsWith('*')) setTimeout(() => dialogues[id] && (demande(n, 'BYE'), finit(n)), 600); }, 700);
      return;
    }
    case 'PRACK': {
      repond(q, voie, 200, 'OK'); if (!d || d.accuse) return; d.accuse = true; note('accusé', { numero: d.numero });
      repond(d.q, voie, 180, 'Ringing', [d.ici]); setTimeout(() => { if (dialogues[id] !== d) return; d.decroche = true; repond(d.q, voie, 200, 'OK', [d.ici]); note('décroché', { numero: d.numero, codec: d.codec }); }, 1500); return;
    }
    case 'ACK': if (d && !d.confirme) { d.confirme = true; note('confirmé', { numero: d.numero }); } return;
    case 'CANCEL': repond(q, voie, 200, 'OK'); if (d && !d.decroche) { repond(d.q, voie, 487, 'Request Terminated'); note('annulé', { numero: d.numero }); finit(d); } return;
    case 'BYE': repond(q, voie, 200, 'OK'); if (d) finit(d); return;
    case 'INFO': repond(q, voie, 200, 'OK'); note('touche', { appel: d?.numero, touche: (/Signal\s*=\s*(\S)/.exec(q.corps) || [, q.corps.trim()])[1], par: 'info' }); return;
    case 'REFER': {
      const vers = q.e['refer-to'][0]; repond(q, voie, 202, 'Accepted', [contact(voie)]); note('transfert', { numero: d?.numero, vers: qui(vers), accompagne: /Replaces/i.test(vers) });
      if (d) setTimeout(() => demande(d, 'NOTIFY', ['Event: refer', 'Subscription-State: terminated;reason=noresource', 'Content-Type: message/sipfrag'], 'SIP/2.0 200 OK\r\n'), 200); return;
    }
    default: return repond(q, voie, 200, 'OK');
  }
}

async function appelle(compte, de, nom) {
  const i = inscrits[compte]; if (!i) return false;
  const id = jeton(), d = dialogues[id] = { id, numero: de, voie: i.voie, cible: i.contact, moi: `"${nom}" <sip:${encodeURIComponent(de)}@${DOMAINE}>;tag=${jeton()}`, lui: `<sip:${compte}@${DOMAINE}>`, cseq: 100 }; d.port = await voix(d);
  demande(d, 'INVITE', TEXTE, sdp(d)); return true;
}

// ---------- Les trois transports.
const u = dgram.createSocket('udp4'); u.on('message', (m, r) => recoit(m.toString(), { nom: 'udp', local: PORT, ip: r.address, port: r.port, envoie: t => u.send(t, r.port, r.address) })); u.bind(PORT, HOTE);
// Un opérateur difficile, comme il en existe : il ignore les questions, et n'accepte une ligne qu'en IPv6.
for (const v6 of [false, true]) { const x = dgram.createSocket(v6 ? 'udp6' : 'udp4'); x.on('error', e => note('pas d’IPv6', { raison: e.code })); x.on('message', (m, r) => recoit(m.toString(), { nom: 'udp', local: PORT + 2, ip: r.address, port: r.port, v6, difficile: true, envoie: t => x.send(t, r.port, r.address) })); x.bind(PORT + 2, v6 ? '::1' : HOTE); }
const flux = (nom, local) => s => { let t = ''; const voie = { nom, local, ip: s.remoteAddress, port: s.remotePort, envoie: x => s.writable && s.write(x) }; s.on('error', () => {}); s.on('data', m => { t += m; for (;;) { t = t.replace(/^(\r\n)+/, ''); const i = t.indexOf('\r\n\r\n'); if (i < 0) return; const n = +((/\r\n(?:content-length|l)\s*:\s*(\d+)/i.exec(t.slice(0, i)) || [, 0])[1]); if (t.length < i + 4 + n) return; const un = t.slice(0, i + 4 + n); t = t.slice(i + 4 + n); recoit(un, voie); } }); };
net.createServer(flux('tcp', PORT)).listen(PORT, HOTE);
if (CLE) tls.createServer({ key: readFileSync(CLE), cert: readFileSync(CERT) }, flux('tls', PORT + 1)).on('tlsClientError', () => note('certificat refusé')).listen(PORT + 1, HOTE);

// ---------- Les commandes des essais.
http.createServer(async (q, r) => {
  const l = new URL(q.url, 'http://x'), p = k => l.searchParams.get(k); let j = { ok: true };
  if (l.pathname === '/journal') j = journal; else if (l.pathname === '/efface') { journal.length = 0; demandes.clear(); }
  else if (l.pathname === '/appelle') j = { ok: await appelle(p('vers') || '1001', p('de') || '0639984107', p('nom') || '') };
  else if (l.pathname === '/raccroche') { for (const d of Object.values(dialogues)) { if (d.decroche) demande(d, 'BYE'); else if (!d.q) d.voie.envoie([`CANCEL ${d.cible} SIP/2.0`, `Via: SIP/2.0/${d.voie.nom.toUpperCase()} ${HOTE}:${d.voie.local};rport;branch=z9hG4bK${d.branche2}`, 'Max-Forwards: 70', 'From: ' + d.moi, 'To: ' + d.lui, 'Call-ID: ' + d.id, `CSeq: ${d.cseq} CANCEL`, 'Content-Length: 0', '', ''].join('\r\n')); finit(d); } }
  else if (l.pathname === '/etat') j = { inscrits: Object.keys(inscrits), appels: Object.values(dialogues).map(d => ({ numero: d.numero, decroche: !!d.decroche, attente: !!d.attente, paquets: d.recus || 0, codec: d.codec })) };
  r.setHeader('content-type', 'application/json'); r.end(JSON.stringify(j));
}).listen(COMMANDE, HOTE, () => console.log(`Faux opérateur : SIP ${PORT}, commandes ${COMMANDE}`));
