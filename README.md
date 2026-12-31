# Alovo

Un téléphone par internet pour iPhone, qui marche avec tous les opérateurs donnant des codes SIP. Swift, SwiftUI, Liquid Glass d’iOS 26 et moteur [PJSIP](https://www.pjsip.org).

- `Sources/Coeur` : la lecture des codes collés, les numéros, la recherche, l’historique. Sans dépendance.
- `Moteur` : les appels, avec PJSIP 2.18, fabriqué par `pjsip.sh` pour avoir l’IPv6.
- `App` : l’interface et le lien avec iOS.
- `faux-operateur` : un opérateur de test. Les essais n’utilisent aucun vrai compte ni aucun vrai numéro.

L’IPA est fabriqué par GitHub Actions, sans signature.

Licence : GPL 2 ou ultérieure, comme PJSIP.
