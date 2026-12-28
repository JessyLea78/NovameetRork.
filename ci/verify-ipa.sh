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

# Vérifie également l'extension réellement exportée : bundle, Team et App Group
# dans les entitlements signés ET dans son provisioning profile embarqué.
share=$(find "$app/PlugIns" -maxdepth 1 -name '*.appex' -print -quit 2>/dev/null)
if [ -z "$share" ]; then
  echo "[preuve] ECHEC : Share Extension absente de l'IPA"
  rm -rf "$travail"
  exit 1
fi
share_ident=$(plutil -extract CFBundleIdentifier raw -o - "$share/Info.plist" 2>/dev/null)
if [ -n "${SHARE_BUNDLE:-}" ] && [ "$share_ident" != "$SHARE_BUNDLE" ]; then
  echo "[preuve] ECHEC : Bundle ID Share ${share_ident} != ${SHARE_BUNDLE}"
  rm -rf "$travail"
  exit 1
fi
expected_group="group.app.rork.vfshalqd7dzrrfyc7qzi1"
expected_team="${TEAM:-RDJBD672X4}"
for entry in "$app|$ident" "$share|$share_ident"; do
  target=${entry%%|*}; target_id=${entry#*|}
  profile_file="$target/embedded.mobileprovision"
  profile_plist="$travail/$(basename "$target").profile.plist"
  signed_plist="$travail/$(basename "$target").signed.plist"
  if ! codesign --verify --strict "$target" >/dev/null 2>&1; then
    echo "[preuve] ECHEC : signature invalide pour $target_id"
    rm -rf "$travail"
    exit 1
  fi
  if ! security cms -D -i "$profile_file" > "$profile_plist" 2>/dev/null; then
    echo "[preuve] ECHEC : profil embarqué illisible pour $target_id"
    rm -rf "$travail"
    exit 1
  fi
  if ! codesign -d --entitlements :- "$target" > "$signed_plist" 2>/dev/null; then
    echo "[preuve] ECHEC : entitlements signés illisibles pour $target_id"
    rm -rf "$travail"
    exit 1
  fi
  if ! python3 - "$profile_plist" "$signed_plist" "$target_id" "$expected_group" "$expected_team" <<'PY'
import plistlib, sys
profile_path, signed_path, bundle, group, team = sys.argv[1:]
with open(profile_path, "rb") as f: profile = plistlib.load(f)
with open(signed_path, "rb") as f: signed = plistlib.load(f)
profile_ent = profile.get("Entitlements", {})
signed_ent = signed.get("Entitlements", signed)
if not str(profile_ent.get("application-identifier", "")).endswith("." + bundle):
    raise SystemExit("profile application-identifier mismatch")
if team not in profile.get("TeamIdentifier", []):
    raise SystemExit("profile TeamIdentifier mismatch")
for label, ent in (("profile", profile_ent), ("signed", signed_ent)):
    if group not in ent.get("com.apple.security.application-groups", []):
        raise SystemExit(label + " App Group missing")
PY
  then
    echo "[preuve] ECHEC : Team/App Group du profil ou de la signature invalide pour $target_id"
    rm -rf "$travail"
    exit 1
  fi
  signed_team=$(codesign -dv --verbose=2 "$target" 2>&1 | sed -n 's/^TeamIdentifier=//p' | head -1)
  if [ "$signed_team" != "$expected_team" ]; then
    echo "[preuve] ECHEC : Team de signature ${signed_team:-ABSENTE} != ${expected_team} pour $target_id"
    rm -rf "$travail"
    exit 1
  fi
  echo "[preuve] $target_id signé par $expected_team avec App Group $expected_group"
done
rm -rf "$travail"

if [ -n "${BUNDLE:-}" ] && [ "$ident" != "$BUNDLE" ]; then
  echo "[preuve] ECHEC : l'IPA porte ${ident} alors que le projet compile ${BUNDLE}"
  exit 1
fi
echo "== /PREUVE IPA =="
