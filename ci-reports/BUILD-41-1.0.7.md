# Build 41 — version 1.0.7

- Run : #50673201585 — <https://github.com/JessyLea78/NovameetRork./actions/runs/50673201585>
- Commit : `068bb2e` — branche `release/1.0.7-build-41`
- Bundle : `com.zola.novameet`

| Contrôle | État |
|---|---|
| Préflight | Résultat : 36 PASS, 0 ECHEC |
| Compilation | OK |
| Tests | Test run with 23 tests in 2 suites passed |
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
sha256       : 8780b78a71689c9155dca1f9cd6d74fefa7805c0fdebbf758c8709097f8e34ac
identifiant  : com.zola.novameet — version 1.0.7 (41)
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
-- configuration serveur embarquée dans le binaire --
url supabase : https://konpsvqdyqrbmcfefabu.supabase.co
cle publique : presente (46 caracteres)sb_publishable_vWQwn8GVzORZYn2N8bZMVg_wRjupoUd
[preuve] remarque : la valeur de secours 'not-configured' est presente (code de Supa.swift)
-- profil de provisionnement embarqué --
nom          : NovaMeet CI IOS_APP_STORE 4ecc7c
uuid         : b2be6477-4ac1-4f74-b90b-62424876b409
expire       : 2027-12-20T19:06:37Z
app-id       : ***.com.zola.novameet
aps          : production
```
