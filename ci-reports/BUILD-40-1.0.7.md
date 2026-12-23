# Build 40 — version 1.0.7

- Run : #50669306882 — <https://github.com/JessyLea78/NovameetRork./actions/runs/50669306882>
- Commit : `3b96fb9` — branche `release/1.0.7-build-40`
- Bundle : `com.zola.novameet`

| Contrôle | État |
|---|---|
| Préflight | Résultat : 32 PASS, 0 ECHEC |
| Compilation | OK |
| Tests | Test run with 19 tests in 1 suite passed |
| Archivage | OK |
| Export IPA | OK |
| TestFlight | aucun envoi |

- Signature : 0bis) coffre : certificat A5969YRWA3 réutilisé (aucune création, aucune révocation)
- Profil : 5) profil du coffre réutilisé : NovaMeet CI IOS_APP_STORE 4ecc7c uuid=b2be6477-4ac1-4f74-b90b-62424876b409
- Coffre : 0bis) coffre de signature enregistré
- Relais d'export : [relais] mappage de signature ramene a com.zola.novameet dans /Users/runner/work/_temp/ExportOptions.plist

## Preuve de l'IPA

```
fichier      : NovaMeet.ipa — 26233443 octets
sha256       : ccdbc1ff5be459c121fa20bff787be59f6141babb310a4f851a24fe69bcbba36
identifiant  : com.zola.novameet — version 1.0.7 (40)
-- signature (codesign) --
Identifier=com.zola.novameet
Format=app bundle with Mach-O thin (arm64)
Authority=iPhone Distribution: Zola Jess (***)
Authority=Apple Worldwide Developer Relations Certification Authority
Authority=Apple Root CA
TeamIdentifier=***
-- droits signes dans le binaire --
{
  "application-identifier" => "***.com.zola.novameet"
  "aps-environment" => "production"
  "beta-reports-active" => true
  "com.apple.developer.applesignin" => [
    0 => "Default"
  ]
  "com.apple.developer.associated-domains" => [
    0 => "applinks:jessylea78.github.io"
    1 => "applinks:novameet-j8czgwt.rork.app"
  ]
  "com.apple.developer.game-center" => true
  "com.apple.developer.team-identifier" => "***"
  "get-task-allow" => false
}
-- profil de provisionnement embarqué --
nom          : NovaMeet CI IOS_APP_STORE 4ecc7c
uuid         : b2be6477-4ac1-4f74-b90b-62424876b409
expire       : 2027-12-20T19:06:37Z
app-id       : ***.com.zola.novameet
aps          : production
```
