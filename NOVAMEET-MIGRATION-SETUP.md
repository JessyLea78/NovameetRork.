# NovaMeet one-time migration runner

Branch: migration/novameet-server-transfer

This workflow transfers data from source project konpsvqdyqrbmcfefabu to destination uarvcwrvizinkmgosgqr. It never writes to the source.

## Required GitHub Actions secrets

In GitHub repository Settings → Secrets and variables → Actions, add:

- NOVAMEET_SOURCE_DB_URL: source PostgreSQL connection URI (old project)
- NOVAMEET_TARGET_DB_URL: destination PostgreSQL connection URI (NovaMeet serveur)
- NOVAMEET_SOURCE_S3_ACCESS_KEY and NOVAMEET_SOURCE_S3_SECRET_KEY: source project's Storage S3 credentials
- NOVAMEET_TARGET_S3_ACCESS_KEY and NOVAMEET_TARGET_S3_SECRET_KEY: destination project's Storage S3 credentials

Use the PostgreSQL connection strings and S3 credentials from each project's own Supabase dashboard. Do not put credentials in repository files, commits, issues, or chat.

## Run

Actions → NovaMeet server migration → Run workflow. Check confirm_full_transfer only when all six secrets are present.

The workflow checks destination emptiness before writing. It stops if it finds Auth users, Storage objects, or public application rows. It takes a private temporary destination dump, copies Auth/public/Storage metadata, then copies the actual objects in the three existing buckets. The source remains read-only.

## Important verification

The workflow reports key source/destination row counts at the end. Treat the migration as incomplete until counts and app login/media tests are reviewed. Edge Function code and secrets, Auth provider settings, SMTP, OAuth, Realtime settings, and other dashboard-level configuration are not copied by this database/Storage job and must be checked separately before switching production traffic.

The dump contains sensitive user data and is held only in the ephemeral GitHub runner. No dump is uploaded as a public artifact.
