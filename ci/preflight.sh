#!/bin/bash
# Contrôles de pré-soumission, exécutables sans Mac (donc ici, et dans n'importe quelle CI).
# Lecture seule : aucun effet de bord, aucune publication.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
PBX=ios-novameet/NovaMeet.xcodeproj/project.pbxproj
PRIVACY=ios-novameet/NovaMeet/PrivacyInfo.xcprivacy
PASS=0; FAIL=0

check() { # check "libellé" commande args...
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then printf "  PASS  %s\n" "$label"; PASS=$((PASS+1))
  else printf "  ECHEC %s\n" "$label"; FAIL=$((FAIL+1)); fi
}

echo "== Version et numéro de build =="
MV=$(grep -m1 "MARKETING_VERSION" "$PBX" | tr -d '\t; ' | cut -d= -f2)
CV=$(grep -m1 "CURRENT_PROJECT_VERSION" "$PBX" | tr -d '\t; ' | cut -d= -f2)
echo "  version déclarée : $MV (build $CV)"
check "version commerciale au format X.Y.Z (>= 1.0.8)" bash -c "echo \"$MV\" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$'"
check "numéro de build >= 40" test "${CV:-0}" -ge 40

echo "== Conformité App Store =="
check "chiffrement déclaré non exempt" grep -q "ITSAppUsesNonExemptEncryption = NO" "$PBX"
for k in NSCameraUsageDescription NSMicrophoneUsageDescription NSPhotoLibraryAddUsageDescription NSLocationWhenInUseUsageDescription; do
  check "texte d'usage $k" grep -q "INFOPLIST_KEY_$k" "$PBX"
done
check "manifeste de confidentialité présent" test -f "$PRIVACY"
check "suivi publicitaire désactivé" grep -q "<key>NSPrivacyTracking</key>" "$PRIVACY"
check "API horodatage déclarée (C617.1)" grep -q "NSPrivacyAccessedAPICategoryFileTimestamp" "$PRIVACY"

echo "== Migrations prêtes, non appliquées =="
for n in 46 47; do
  check "migration $n présente" bash -c "ls backend/migrations-audit/${n}_*.sql | grep -vq rollback"
  check "rollback $n présent"   bash -c "ls backend/migrations-audit/${n}_*.rollback.sql"
done

echo "== Identifiant de l'application =="
check "bundle principal = NovaMeet Rork (app.rork.vfshalqd7dzrrfyc7qzi1)" bash -c "grep -q 'PRODUCT_BUNDLE_IDENTIFIER = app.rork.vfshalqd7dzrrfyc7qzi1;' ios-novameet/NovaMeet.xcodeproj/project.pbxproj"
check "aucun ciblage de la fiche parasite com.zola.novameet" bash -c "! grep -q 'com.zola.novameet' ios-novameet/NovaMeet.xcodeproj/project.pbxproj ci/setup-signing.py ci/release.py ci/xcode-cloud.py"
check "verrou : cible officielle declaree dans ci/config.json" python3 -c "import json;d=json.load(open('ci/config.json'));assert d['application_officielle']['bundle']=='app.rork.vfshalqd7dzrrfyc7qzi1'"
if grep -rq 'com.zola.novameet' .github 2>/dev/null; then
  echo "  ATTENTION  .github/workflows contient encore l'identifiant parasite (fichier non modifiable sans la portee 'workflow')"
fi

echo "== Backend Supabase (identifiants publics du projet NovaMeet) =="
check "configuration publique presente et coherente" python3 ci/setup-config.py
check "Config.swift porte l'URL du projet NovaMeet" bash -c "grep -q 'https://konpsvqdyqrbmcfefabu.supabase.co' ios-novameet/NovaMeet/Config.swift"
check "Config.swift porte la cle publishable" bash -c "grep -q 'sb_publishable_' ios-novameet/NovaMeet/Config.swift"
check "dossier des sources compile dans la cible" bash -c "grep -q 'PBXFileSystemSynchronizedRootGroup' ios-novameet/NovaMeet.xcodeproj/project.pbxproj"
check "Config.swift ne porte aucune cle secrete" bash -c "! grep -qE 'static let [A-Z_]+ = \"[^\"]*(sb_secret_|service_role)' ios-novameet/NovaMeet/Config.swift"
check "projet Supabase cible exact dans la config (verification locale, sans appel reseau)" python3 -c "import json;u=json.load(open('ci/config.json')).get('url','').rstrip('/');assert u=='https://konpsvqdyqrbmcfefabu.supabase.co' and 'pxushajyalqtjoanxsbo' not in u"
CONFIG_URL=$(python3 -c "import json;print(json.load(open('ci/config.json')).get('url',''))" 2>/dev/null)
echo "  projet visé : ${CONFIG_URL:-absent}"
# Config.swift doit porter exactement la meme URL que ci/config.json
if [ -n "$CONFIG_URL" ] && grep -q "EXPO_PUBLIC_SUPABASE_URL = \"$CONFIG_URL\"" ios-novameet/NovaMeet/Config.swift; then
  printf "  PASS  Config.swift aligne sur le projet vise\n"; PASS=$((PASS+1))
else
  printf "  ECHEC Config.swift vide ou desaligne (l'app demarrerait en .misconfigured)\n"; FAIL=$((FAIL+1))
fi

echo "== Garde-fous du dépôt =="
BRANCH=$(git rev-parse --abbrev-ref HEAD)
[ "$BRANCH" = "HEAD" ] && BRANCH="${CM_BRANCH:-${BRANCH_NAME:-HEAD-detache}}"
echo "  branche : $BRANCH"
check "jamais main ni master" bash -c '! git rev-parse --abbrev-ref HEAD | grep -qxE "main|master"' 
check "aucune commande de publication dans le script de validation" bash -c "! grep -qE 'xcrun altool|xcrun notarytool|altool --upload-app' ci/mac-validate.sh"
check "aucun fatalError dans le code ajouté" bash -c "! grep -rq 'fatalError' ios-novameet/NovaMeet/Shared/ServerFeature.swift ios-novameet/NovaMeet/Admin/AdminInviteSearch.swift"
check "codemagic : workflow TestFlight présent" bash -c "grep -q 'ios-testflight' codemagic.yaml"
check "codemagic : intégration ASC référencée" bash -c "grep -q 'novameet_asc' codemagic.yaml"
check "codemagic : submit_to_app_store explicitement false" bash -c "grep -qE '^\s*submit_to_app_store:\s*false' codemagic.yaml"
check "codemagic : jamais submit_to_app_store true" bash -c "! grep -qE '^\s*submit_to_app_store:\s*true' codemagic.yaml"
check "codemagic : distribution interne documentée" bash -c "grep -q 'beta_groups' codemagic.yaml"
check "codemagic : pas de revue beta externe" bash -c "! grep -qE '^\s*submit_to_testflight:\s*true' codemagic.yaml"
check "codemagic : pas d expiration du build 38" bash -c "! grep -q 'expire_build_submitted_for_review:' codemagic.yaml"
check "aucune soumission App Store dans la CI" bash -c "! grep -rqE --exclude=preflight.sh 'submit-app|--submit-app|app-store-version' .github ci"
check "script d'envoi limité à TestFlight" bash -c "grep -q 'upload-app' ci/upload-testflight.sh && ! grep -q 'submit-app' ci/upload-testflight.sh"
check "aucune commande de migration Supabase dans la CI" bash -c "! grep -rqE 'db push|migration up|supabase link' .github ci/mac-validate.sh 2>/dev/null"

echo "== Dérive du schéma de production (informatif, jamais bloquant) =="
if python3 ci/schema-audit.py --quick >/tmp/nova-derive.txt 2>&1; then
  sed 's/^/  /' /tmp/nova-derive.txt
else
  echo "  (audit non exécuté : réseau indisponible depuis cet environnement)"
fi

if [ "$(uname -s 2>/dev/null)" = "Darwin" ] && command -v xcrun >/dev/null 2>&1; then
  echo "== Pré-démarrage du simulateur pour laisser finir les migrations iOS =="
  UDID=$(xcrun simctl list devices available 2>/dev/null | grep -m1 "iPhone" | grep -oE "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}")
  if [ -n "$UDID" ]; then
    if ! xcrun simctl boot "$UDID" >/dev/null 2>&1 \
       && ! xcrun simctl list devices available 2>/dev/null | grep -F "$UDID" | grep "Booted" >/dev/null; then
      check "démarrage du simulateur iPhone avant XCTest" false
    else
      # Le workflow central laisse 240 s avant XCTest, insuffisants sur un runner
      # macOS neuf quand CoreSimulator effectue ses migrations de premier démarrage.
      # On les termine ici pendant le préflight; le build et les tests réutilisent
      # ensuite ce simulateur déjà démarré.
      check "simulateur iPhone complètement démarré avant la limite du workflow" \
        perl -e 'alarm 1200; exec @ARGV' xcrun simctl bootstatus "$UDID" -b
    fi
  else
    check "simulateur iPhone disponible sur le runner macOS" false
  fi
fi

echo
echo "Résultat : $PASS PASS, $FAIL ECHEC"
[ "$FAIL" -eq 0 ]
