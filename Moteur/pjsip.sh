#!/bin/bash
# Fabrique PJSIP 2.18 avec la recette de ses auteurs, plus l’IPv6 : le paquet tout prêt qu’ils livrent ne le contient pas, et certains opérateurs l’exigent.
# Résultat : Moteur/PJSIP.xcframework. Une dizaine de minutes, gardé ensuite en réserve par GitHub.
set -euo pipefail
ici=$(cd "$(dirname "$0")" && pwd); dans=$(mktemp -d)
git clone -q --depth 1 --branch 2.18 https://github.com/pjsip/pjproject "$dans/pjproject" 2> /dev/null
cd "$dans/pjproject"
[ "$(git rev-parse HEAD)" = bd4a7189d83d94237b6f42f3b8274664dbe6ff94 ] || { echo "Ce n’est pas la version prévue de PJSIP"; exit 1; }
perl -0pi -e 's|(/\* build-xcframework\.sh appends)|#undef  PJ_HAS_IPV6\n#define PJ_HAS_IPV6                         1\n\n$1|' build/apple/config_site.h
grep -q '^#define PJ_HAS_IPV6 *1' build/apple/config_site.h
# Pendant une connexion chiffrée, iOS ne connaît pas toujours déjà l’adresse locale. PJSIP abandonnait alors (PJ_EINVALIDOP) : il garde maintenant celle qu’il avait.
perl -0pi -e 's/(if \(!(?:path|endpoint)\)\n\s+)return PJ_EINVALIDOP;/$1return adresse_inconnue(ssock, addr, namelen);/g; s|(/\* Get address of local endpoint \*/\n)|static pj_status_t adresse_inconnue(pj_ssl_sock_t *ssock, pj_sockaddr_t *addr, int *namelen)\n{\n    pj_sockaddr_init(ssock->param.sock_af, addr, NULL, 0);\n    *namelen = pj_sockaddr_get_len(addr);\n    return PJ_SUCCESS;\n}\n\n$1|' pjlib/src/pj/ssl_sock_apple.m
perl -0pi -e 's/if \((tp_addr->addr\.sa_family == addr\.addr\.sa_family &&\n\s+pj_sockaddr_cmp\(tp_addr, &addr\) != 0)\)/if (pj_sockaddr_has_addr(&addr) && $1)/' pjsip/src/pjsip/sip_transport_tls.c
[ "$(grep -c adresse_inconnue pjlib/src/pj/ssl_sock_apple.m)" = 3 ] && grep -q 'if (pj_sockaddr_has_addr(&addr) && tp_addr' pjsip/src/pjsip/sip_transport_tls.c || { echo "La réparation de PJSIP ne s’applique plus"; exit 1; }
code=0; ./build/apple/build-xcframework.sh > "$dans/journal.log" 2>&1 || code=$?
tail -n 25 "$dans/journal.log"; [ $code = 0 ] || exit $code
rm -rf "$ici/PJSIP.xcframework"; cp -R out/dist/PJSIP.xcframework "$ici/"
grep -rh 'PJ_HAS_IPV6 ' "$ici/PJSIP.xcframework" | sort | uniq -c
