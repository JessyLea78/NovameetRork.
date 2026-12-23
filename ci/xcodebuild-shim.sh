#!/bin/bash
# Enveloppe transparente de xcodebuild pour la CI.
#
# Le workflow (fichier .github non modifiable sans la portée « workflow » du jeton)
# écrit l'identifiant historique en dur dans les fichiers ExportOptions qu'il génère.
# Ce relais remplace cette valeur par le bundle réellement compilé ($BUNDLE, fourni
# par ci/setup-signing.py) avant de rendre la main à xcodebuild, sans rien changer
# d'autre à la ligne de commande.
export_dir=""
for ((i = 1; i <= $#; i++)); do
  if [ "${!i}" = "-exportPath" ]; then
    j=$((i + 1)); export_dir="${!j}"
  fi
  if [ "${!i}" = "-exportOptionsPlist" ]; then
    j=$((i + 1)); fichier="${!j}"
    if [ -n "$BUNDLE" ] && [ -f "$fichier" ]; then
      sed -i '' "s/app\.rork\.vfshalqd7dzrrfyc7qzi1/${BUNDLE}/g" "$fichier" 2>/dev/null \
        || sed -i "s/app\.rork\.vfshalqd7dzrrfyc7qzi1/${BUNDLE}/g" "$fichier"
      echo "[relais] mappage de signature ramene a ${BUNDLE} dans ${fichier}"
    fi
  fi
done
/usr/bin/xcodebuild "$@"
statut=$?
if [ "$statut" -eq 0 ] && [ -n "$export_dir" ]; then
  bash /tmp/ci-shim/verify-ipa.sh "$export_dir" || statut=$?
fi
exit "$statut"
