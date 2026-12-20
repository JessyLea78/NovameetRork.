# Vérification locale de la logique testée (hors simulateur)

La cible de tests iOS (`NovaMeetTests`) ne peut pas être jouée sans runner macOS.
Ce paquet SwiftPM permet d'exécuter **réellement**, sur n'importe quel Linux avec Swift 6,
les tests de `NovaMeetTests.swift` qui ne dépendent ni d'UIKit ni de SwiftUI.

```bash
cd tools/swift-logic-tests && swift test
```

Aujourd'hui : **15 tests sur 16** (le 16e est le test vide fourni par Rork).

## Deux écarts assumés avec le dépôt

1. `nonisolated` est retiré des copies : ce modificateur sur un type exige Swift 6.1
   (Xcode 16.4, utilisé par la CI). Le toolchain Linux public est en 6.0.3.
   Aucun autre changement de code.
2. `import CryptoKit` devient `import Crypto` (swift-crypto) : CryptoKit est propre à Apple.

Les fichiers copiés sont ceux de production ; toute évolution doit être reportée ici.
