#!/usr/bin/env bash
# Configures Brevo (free plan, 300 e-mails/day) as the SMTP sender of Supabase Auth, then applies the French templates.
# Secrets are read from the project's env (rork env set BREVO_SMTP_LOGIN/BREVO_SMTP_KEY --secret) and never printed.
# Required env: BREVO_SMTP_LOGIN, BREVO_SMTP_KEY (secrets), BREVO_SENDER_EMAIL (a sender verified in Brevo).
set -euo pipefail
cd "$(dirname "$0")/../email-templates"
SENDER=$(rork env get BREVO_SENDER_EMAIL --reveal)
rork supabase auth config set smtp_host=smtp-relay.brevo.com smtp_port=587 \
  'smtp_user=env(BREVO_SMTP_LOGIN)' 'smtp_pass=env(BREVO_SMTP_KEY)' \
  "smtp_admin_email=$SENDER" smtp_sender_name=NovaMeet smtp_max_frequency=60 rate_limit_email_sent=30 --json
rork supabase auth config set \
  'mailer_subjects_confirmation=Confirme ton adresse e-mail NovaMeet' \
  'mailer_subjects_recovery=Réinitialise ton mot de passe NovaMeet' \
  'mailer_subjects_email_change=Confirme ta nouvelle adresse NovaMeet' \
  "mailer_templates_confirmation_content=$(cat confirmation.html)" \
  "mailer_templates_recovery_content=$(cat recovery.html)" \
  "mailer_templates_email_change_content=$(cat email_change.html)" --json
