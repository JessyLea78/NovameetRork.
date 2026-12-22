#!/bin/bash
# Preuves vérifiables sur l'IPA réellement exporté : identifiant, signature, droits,
# profil embarqué. Appelé par le relais xcodebuild (ci/xcodebuild-shim.sh).
set -u
dossier="${1:?dossier export attendu}"
ipa=$(find "$dossier" -maxdepth 2 -name '*.ipa' | head -1)
if [ -z "$ipa" ]; then
  echo "[preuve] aucun IPA dans ${dossier}"
  exit 0
fi
travail=$(mktemp -d)
unzip -q "$ipa" -d "$travail"
app=$(find "$travail/Payload" -maxdepth 1 -name '*.app' | head -1)

ident=$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist" 2>/dev/null)
version=$(plutil -extract CFBundleShortVersionString raw -o - "$app/Info.plist" 2>/dev/null)
build=$(plutil -extract CFBundleVersion raw -o - "$app/Info.plist" 2>/dev/null)
taille=$(stat -f%z "$ipa" 2>/dev/null || stat -c%s "$ipa")
empreinte=$(shasum -a 256 "$ipa" | cut -d' ' -f1)

echo "== PREUVE IPA =="
echo "fichier      : $(basename "$ipa") — ${taille} octets"
echo "sha256       : ${empreinte}"
echo "identifiant  : ${ident} — version ${version} (${build})"
famille=$(python3 - "$app/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "rb") as f:
    info = plistlib.load(f)
print(",".join(str(x) for x in info.get("UIDeviceFamily", [])))
PY
)
echo "UIDeviceFamily : ${famille:-ABSENTE} (1=iPhone, 2=iPad)"
if [ "$famille" != "1" ]; then
  echo "[preuve] ECHEC : l'IPA doit cibler exclusivement iPhone (UIDeviceFamily=[1])"
  rm -rf "$travail"
  exit 1
fi
echo "-- signature (codesign) --"
codesign -dv --verbose=2 "$app" 2>&1 | grep -E "^(Identifier|Format|Authority|TeamIdentifier|Timestamp)" || true
echo "-- droits signes dans le binaire --"
codesign -d --entitlements :- "$app" > "$travail/droits.plist" 2>/dev/null
plutil -p "$travail/droits.plist" 2>/dev/null | head -20 || echo "droits illisibles"
echo "-- configuration serveur embarquée dans le binaire --"
binaire="$app/$(plutil -extract CFBundleExecutable raw -o - "$app/Info.plist" 2>/dev/null)"
ref=$(strings "$binaire" 2>/dev/null | grep -m1 -o "https://[a-z0-9]*\.supabase\.co")
cle=$(strings "$binaire" 2>/dev/null | grep -m1 -o "sb_publishable_[A-Za-z0-9_]*")
echo "url supabase : ${ref:-ABSENTE}"
if [ -n "$cle" ]; then
  echo "cle publique : presente (${#cle} caracteres, prefixe ${cle%%_*}_${cle#*_})"
else
  echo "cle publique : ABSENTE"
fi
if [ -z "$ref" ] || [ -z "$cle" ]; then
  echo "[preuve] ECHEC : la configuration serveur est absente du binaire compile"
  exit 1
fi
echo "-- profil de provisionnement embarqué --"
if security cms -D -i "$app/embedded.mobileprovision" > "$travail/profil.plist" 2>/dev/null; then
  echo "nom          : $(plutil -extract Name raw -o - "$travail/profil.plist")"
  echo "uuid         : $(plutil -extract UUID raw -o - "$travail/profil.plist")"
  echo "expire       : $(plutil -extract ExpirationDate raw -o - "$travail/profil.plist")"
  echo "app-id       : $(plutil -extract Entitlements.application-identifier raw -o - "$travail/profil.plist")"
  echo "aps          : $(plutil -extract Entitlements.aps-environment raw -o - "$travail/profil.plist")"
else
  echo "profil illisible"
fi
rm -rf "$travail"

if [ -n "${BUNDLE:-}" ] && [ "$ident" != "$BUNDLE" ]; then
  echo "[preuve] ECHEC : l'IPA porte ${ident} alors que le projet compile ${BUNDLE}"
  exit 1
fi
echo "== /PREUVE IPA =="
