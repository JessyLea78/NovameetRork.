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

The workflow verifies both database connections and tests S3 access to all three buckets before transferring anything. It stops if it finds Auth users or public application rows. It copies Storage objects first (so an interrupted S3 sync can be resumed), then imports Auth and public data in one database transaction. The Auth users are imported first; public foreign keys are temporarily removed and revalidated after the copy; application triggers are suppressed during import to avoid notifications and counter side effects. The profile-bootstrap trigger function is temporarily neutralized and restored in the same transaction. Supabase-managed tables that reject direct inserts, including auth.schema_migrations and Storage's internal migration/vector tables, are excluded. Temporary Auth sessions and refresh tokens are deliberately not copied, so users may need to sign in again; password hashes, identities, MFA factors and recovery data are included. The source remains read-only. Both projects are in eu-west-1 and the direct Storage S3 hostname is used.

## Important verification

The workflow compares exact row counts for every public application table, Auth users and identities, and Storage objects at the end. Treat the migration as incomplete until counts and app login/media tests are reviewed. Edge Function code and secrets, Auth provider settings, SMTP, OAuth, Realtime settings, and other dashboard-level configuration are not copied by this database/Storage job and must be checked separately before switching production traffic.

The dump contains sensitive user data and is held only in the ephemeral GitHub runner. No dump is uploaded as a public artifact.
