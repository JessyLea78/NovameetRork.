# Build 42 — version 1.0.7

- Run : #50682426118 — <https://github.com/JessyLea78/NovameetRork./actions/runs/50682426118>
- Commit : `ed818bf` — branche `release/1.0.7-build-42`
- Bundle : `app.rork.vfshalqd7dzrrfyc7qzi1`

| Contrôle | État |
|---|---|
| Préflight | Résultat : 37 PASS, 0 ECHEC |
| Compilation | OK |
| Tests | Test run with 23 tests in 2 suites passed |
| Archivage | OK |
| Export IPA | OK |
| TestFlight | effectué |

- Signature : 0bis) bundle app.rork.vfshalqd7dzrrfyc7qzi1 différent du coffre (com.zola.novameet) : certificat réutilisé, profil refait pour cette cible
- Profil : 5) profil créé (IOS_APP_STORE) id=4YFZ6MZMUS uuid=b2cd3468-db0e-4754-abc6-337ebb678110
- Coffre : 0bis) coffre de signature enregistré
- Relais d'export : [relais] mappage de signature ramene a app.rork.vfshalqd7dzrrfyc7qzi1 dans /Users/runner/work/_temp/ExportOptions.plist

## Preuve de l'IPA

```
fichier      : NovaMeet.ipa — 26233543 octets
sha256       : ba544cd33084639c328e2f8736aaf97a36488510a089548c241292a77a94e50d
identifiant  : app.rork.vfshalqd7dzrrfyc7qzi1 — version 1.0.7 (42)
-- signature (codesign) --
Identifier=app.rork.vfshalqd7dzrrfyc7qzi1
Format=app bundle with Mach-O thin (arm64)
Authority=iPhone Distribution: Zola Jess (***)
Authority=Apple Worldwide Developer Relations Certification Authority
Authority=Apple Root CA
TeamIdentifier=***
-- droits signes dans le binaire --
{
  "application-identifier" => "***.app.rork.vfshalqd7dzrrfyc7qzi1"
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
cle publique : presente (46 caracteres, prefixe sb_publishable_vWQwn8GVzORZYn2N8bZMVg_wRjupoUd)
-- profil de provisionnement embarqué --
nom          : NovaMeet CI IOS_APP_STORE 62b039
uuid         : b2cd3468-db0e-4754-abc6-337ebb678110
expire       : 2027-12-20T19:06:37Z
app-id       : ***.app.rork.vfshalqd7dzrrfyc7qzi1
aps          : production
```
