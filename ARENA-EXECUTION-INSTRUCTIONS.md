# Arena execution instructions — NovaMeet

This file is the durable handoff for Arena. Read and execute it from the current branch; do not rely on GitHub PR comments, because the Arena SSH deploy key cannot read the private repository's REST API comments.

## Starting point
- Repository: `JessyLea78/NovameetRork.`
- Work branch: `coordination/arena-handoff`
- Latest reported commit before this handoff: `7b14385` — `ci(ios): compile on a GitHub macOS runner and prepare the TestFlight upload`
- Keep all existing commits. Verify the actual remote HEAD before editing.
- Do not modify `main`, merge the PR, change build 38, apply Supabase migrations, or incur paid usage without explicit owner approval.

## Priority 1 — get a real compile result
1. Inspect `.github/workflows/ios-build.yml` and `.github/README-CI.md` carefully. Validate YAML, Xcode version, scheme, project/workspace paths, simulator destination, dependency resolution, artifact retention, and conditions.
2. Use the existing GitHub-hosted macOS workflow as the preferred runner. Check whether a workflow run can be dispatched using an already-authenticated mechanism available to your session. Do not assume SSH deploy-key access grants Actions API access.
3. If dispatch is not possible from your session, leave the workflow ready for manual dispatch and state exactly that one UI action is required. Do not falsely claim compilation.
4. Keep the first compile/test path unsigned and simulator-only. Run it before attempting archive/signing. Fix any errors found and rerun until it succeeds or a concrete external blocker is reached.
5. Check available GitHub Actions quota before consuming macOS minutes. Do not exceed included/free quota and do not enable paid overage. If quota cannot be verified, do not start a potentially billable run.

## Priority 2 — prepare signing and TestFlight without exposing secrets
1. Inspect repository workflow configuration and documented secret names. Never print secret values or commit credentials.
2. Check for already-configured Apple signing and App Store Connect credentials through supported, authenticated mechanisms. Do not infer their existence from a README.
3. Required names currently documented are `APPLE_TEAM_ID`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_API_KEY_P8`. Verify whether each is actually configured without revealing values.
4. Do not upload to TestFlight or submit to Apple unless credentials are confirmed and the owner has explicitly authorized that release action. If a credential is genuinely missing, complete all independent work first and report only the exact missing item and the precise place it must be configured.

## Priority 3 — inspect the real Supabase schema safely
1. The only relevant project is `konpsvqdyqrbmcfefabu`. Do not use any other Supabase project.
2. Search existing project configuration, generated database types, migration history, and available authenticated connections.
3. If a valid read-only connection exists, inspect `information_schema` / `pg_catalog` for actual tables, columns, foreign keys, and constraints. Never expose tokens.
4. If no valid connection exists, do not fabricate schema or claim the database is inaccessible until all configured connection paths have been checked.
5. Do not apply migrations or alter data. Based on verified schema only, prepare code and paired migration/rollback files for remaining lots 3–6 on this branch.

## Priority 4 — finish and validate the code
- Recheck lots 1, 2, and 7, then continue lots 3–6 only where schema and requirements are established.
- Add meaningful Swift tests for business logic where feasible. Clearly distinguish XCTest from local PostgreSQL/SQL checks.
- Preserve existing working login, Google/Apple auth, calls, lives, and other confirmed functionality.
- Commit and push coherent changes to `coordination/arena-handoff`; report exact SHAs, CI run URLs, test results, and artifact links.

## Required response format
Do not return another generic list of missing tools. Report:
1. What you actually inspected and executed.
2. Exact workflow run URL and compile/test result, or the single precise reason dispatch was impossible.
3. Which Apple secrets are present/missing (names only, never values).
4. Whether read-only access to the exact Supabase project succeeded and what schema was verified.
5. Commits pushed and the next concrete action, if any.

If a task is blocked by a capability your session truly lacks, finish every independent task first. Ask the owner only for the single indispensable permission/action, with exact UI path and no repeated setup requests.
