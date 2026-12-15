#!/usr/bin/env bash
# Applies the French e-mail templates (backend/email-templates) to Supabase Auth. Needs SUPABASE_ACCESS_TOKEN.
set -euo pipefail
REF=konpsvqdyqrbmcfefabu; D="$(dirname "$0")/../email-templates"
jq -n --rawfile c "$D/confirmation.html" --rawfile r "$D/recovery.html" --rawfile e "$D/email_change.html" '{
  mailer_subjects_confirmation: "Votre code NovaMeet", mailer_templates_confirmation_content: $c,
  mailer_subjects_recovery: "Réinitialisation de votre mot de passe NovaMeet", mailer_templates_recovery_content: $r,
  mailer_subjects_email_change: "Confirmez votre nouvelle adresse e-mail", mailer_templates_email_change_content: $e }' |
curl -sS -X PATCH "https://api.supabase.com/v1/projects/$REF/config/auth" -H "Authorization: Bearer $SUPABASE_ACCESS_TOKEN" \
  -H "Content-Type: application/json" --data @- | jq "if .message then . else {mailer_subjects_recovery, mailer_subjects_confirmation} end"
