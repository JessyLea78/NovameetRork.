#!/bin/bash
# Archive signée + IPA + envoi vers TestFlight. À exécuter sur un Mac connecté à App Store Connect.
# N'envoie QUE vers TestFlight : aucune soumission à la revue App Store, aucune publication.
#
# Prérequis, une seule fois :
#   - un Mac avec Xcode 16.4+ et le certificat de distribution de l'équipe RDJBD672X4 ;
#   - la clé API App Store Connect dans ~/private_keys/AuthKey_<KEY_ID>.p8 ;
#   - l'identifiant de clé et l'identifiant d'émetteur exportés dans l'environnement.
#
#   export ASC_KEY_ID=xxxxxxxxxx
#   export ASC_ISSUER_ID=xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
#   export APPLE_TEAM_ID=RDJBD672X4
#   bash ci/upload-testflight.sh
set -euo pipefail

PROJECT="${PROJECT:-ios-novameet/NovaMeet.xcodeproj}"
SCHEME="${SCHEME:-NovaMeet}"
KEY_PATH="${ASC_KEY_PATH:-$HOME/private_keys/AuthKey_${ASC_KEY_ID:-}.p8}"
OUT="$PWD/build"

: "${ASC_KEY_ID:?ASC_KEY_ID manquant}"
: "${ASC_ISSUER_ID:?ASC_ISSUER_ID manquant}"
: "${APPLE_TEAM_ID:?APPLE_TEAM_ID manquant}"
[ -f "$KEY_PATH" ] || { echo "Clé API introuvable : $KEY_PATH"; exit 1; }

VERSION=$(grep -m1 "MARKETING_VERSION" "$PROJECT/project.pbxproj" | tr -d '\t; ' | cut -d= -f2)
BUILD=$(grep -m1 "CURRENT_PROJECT_VERSION" "$PROJECT/project.pbxproj" | tr -d '\t; ' | cut -d= -f2)
echo "Cible : NovaMeet $VERSION (build $BUILD)"

echo "=== 1/3 archive Release signée ==="
xcodebuild archive \
  -project "$PROJECT" -scheme "$SCHEME" \
  -destination 'generic/platform=iOS' -configuration Release \
  -archivePath "$OUT/NovaMeet.xcarchive" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" | tail -40

echo "=== 2/3 export IPA (méthode app-store-connect) ==="
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>${APPLE_TEAM_ID}</string>
  <key>uploadSymbols</key><true/>
  <key>destination</key><string>export</string>
</dict></plist>
PLIST
xcodebuild -exportArchive \
  -archivePath "$OUT/NovaMeet.xcarchive" \
  -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -allowProvisioningUpdates \
  -authenticationKeyPath "$KEY_PATH" \
  -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" | tail -20

IPA=$(find "$OUT/export" -name '*.ipa' | head -1)
[ -n "$IPA" ] || { echo "Aucune IPA produite"; exit 1; }
echo "IPA : $IPA ($(du -h "$IPA" | cut -f1))"

echo "=== 3/3 envoi TestFlight (aucune soumission App Store) ==="
xcrun altool --upload-app -f "$IPA" -t ios \
  --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"

echo
echo "Build $BUILD déposée. Elle apparaîtra dans App Store Connect > TestFlight"
echo "après le traitement d'Apple (5 à 30 min), puis à ajouter au groupe de testeurs internes."
