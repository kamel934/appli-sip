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
code=0; ./build/apple/build-xcframework.sh > "$dans/journal.log" 2>&1 || code=$?
tail -n 25 "$dans/journal.log"; [ $code = 0 ] || exit $code
rm -rf "$ici/PJSIP.xcframework"; cp -R out/dist/PJSIP.xcframework "$ici/"
grep -rh 'PJ_HAS_IPV6 ' "$ici/PJSIP.xcframework" | sort | uniq -c
