#!/bin/bash
# Validation complète d'un projet iOS sur n'importe quel Mac (local ou runner CI).
# Ne publie rien : ni TestFlight, ni App Store. Archive non signée par défaut.
#
#   bash ci/mac-validate.sh              # compilation + tests + archive non signée
#   bash ci/mac-validate.sh --skip-archive
#
# Variables optionnelles pour produire un IPA (jamais utilisées sans accord explicite) :
#   TEAM_ID=RDJBD672X4  ASC_KEY_ID=...  ASC_ISSUER_ID=...  ASC_KEY_PATH=/chemin/AuthKey.p8
set -uo pipefail

PROJECT="${PROJECT:-ios-novameet/NovaMeet.xcodeproj}"
SCHEME="${SCHEME:-NovaMeet}"
REPORT_DIR="${REPORT_DIR:-ci-reports}"
BUILD_LOG="build-simulator.log"
TEST_LOG="build-tests.log"
ARCHIVE_LOG="build-archive.log"
SKIP_ARCHIVE=0
[ "${1:-}" = "--skip-archive" ] && SKIP_ARCHIVE=1

mkdir -p "$REPORT_DIR"
STATUT="INCONNU"
TESTS="non executes"
ARCHIVE="non tentee"
ERREURS=0

# Alarme portable : macOS n'a pas « timeout » par défaut.
borne() { local s=$1; shift; perl -e 'alarm shift; exec @ARGV' "$s" "$@"; }

echo "=== 1/4 compilation (simulateur, sans signature) ==="
borne 1500 xcodebuild -project "$PROJECT" -scheme "$SCHEME" \
  -destination 'generic/platform=iOS Simulator' -configuration Debug \
  CODE_SIGNING_ALLOWED=NO build > "$BUILD_LOG" 2>&1
if grep -q "BUILD SUCCEEDED" "$BUILD_LOG"; then STATUT="BUILD SUCCEEDED"; else STATUT="BUILD FAILED"; fi
echo "$STATUT"

if [ "$STATUT" = "BUILD SUCCEEDED" ]; then
  echo "=== 2/4 tests unitaires ==="
  UDID=$(xcrun simctl list devices available | grep -m1 "iPhone" \
    | grep -oE "[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}")
  if [ -n "$UDID" ]; then
    xcrun simctl boot "$UDID" 2>/dev/null || true
    borne 300 xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1 || true
    borne 900 xcodebuild test -project "$PROJECT" -scheme "$SCHEME" \
      -destination "id=$UDID" -only-testing:NovaMeetTests \
      -parallel-testing-enabled NO -test-timeouts-enabled YES \
      -maximum-test-execution-time-allowance 180 \
      CODE_SIGNING_ALLOWED=NO > "$TEST_LOG" 2>&1
    RESUME=$(grep -oE "Test run with [0-9]+ tests? [a-z]+.*" "$TEST_LOG" | tail -1)
    if grep -qE "TEST SUCCEEDED" "$TEST_LOG" || echo "$RESUME" | grep -q passed; then
      TESTS="${RESUME:-TEST SUCCEEDED}"
    else
      TESTS="ECHEC — $(grep -cE '✘|error:' "$TEST_LOG") ligne(s) en echec"
    fi
  else
    TESTS="aucun simulateur iPhone disponible"
  fi
  echo "$TESTS"
else
  echo "=== 2/4 tests sautés (compilation en échec) ==="
fi

if [ "$SKIP_ARCHIVE" = "0" ] && [ "$STATUT" = "BUILD SUCCEEDED" ]; then
  echo "=== 3/4 archive Release non signée (aucun envoi) ==="
  borne 1500 xcodebuild archive -project "$PROJECT" -scheme "$SCHEME" \
    -destination 'generic/platform=iOS' -configuration Release \
    -archivePath "$PWD/build/NovaMeet.xcarchive" \
    CODE_SIGNING_ALLOWED=NO > "$ARCHIVE_LOG" 2>&1
  if grep -q "ARCHIVE SUCCEEDED" "$ARCHIVE_LOG"; then ARCHIVE="archive non signee OK"; else ARCHIVE="archive en echec"; fi
  echo "$ARCHIVE"

  if [ -n "${ASC_KEY_PATH:-}" ] && [ -n "${TEAM_ID:-}" ]; then
    echo "=== 4/4 export IPA (signé) — ne se fait que si les secrets sont présents ==="
    cat > ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>teamID</key><string>${TEAM_ID}</string>
  <key>uploadSymbols</key><true/>
  <key>destination</key><string>export</string>
</dict></plist>
PLIST
    borne 900 xcodebuild -exportArchive -archivePath "$PWD/build/NovaMeet.xcarchive" \
      -exportPath "$PWD/build/export" -exportOptionsPlist ExportOptions.plist \
      -allowProvisioningUpdates -authenticationKeyPath "${ASC_KEY_PATH}" \
      -authenticationKeyID "${ASC_KEY_ID:-}" -authenticationKeyIssuerID "${ASC_ISSUER_ID:-}" \
      >> "$ARCHIVE_LOG" 2>&1
    ls build/export/*.ipa 2>/dev/null && echo "IPA produite" || echo "export IPA en echec"
  else
    echo "=== 4/4 export IPA sauté : aucun secret de signature fourni (comportement voulu) ==="
  fi
fi

{
  echo "# Validation locale — $(date -u +%FT%TZ)"
  echo "commit: $(git rev-parse HEAD 2>/dev/null || echo inconnu)"
  echo "statut_compilation: ${STATUT}"
  echo "tests: ${TESTS}"
  echo "archive: ${ARCHIVE}"
  echo
  echo "## ERREURS"
  grep -E "error:|BUILD FAILED" "$BUILD_LOG" 2>/dev/null | tail -30 || echo "aucune"
  echo
  echo "## TESTS (extrait)"
  tail -20 "$TEST_LOG" 2>/dev/null || echo "journal absent"
  echo
  echo "## ARCHIVE (extrait)"
  tail -10 "$ARCHIVE_LOG" 2>/dev/null || echo "journal absent"
} > "$REPORT_DIR/last-build.log"

echo
echo "Rapport écrit dans $REPORT_DIR/last-build.log"
[ "$STATUT" = "BUILD SUCCEEDED" ] || exit 1
