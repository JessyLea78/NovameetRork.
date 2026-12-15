# NovaMeet — coordination handoff

## Non-negotiable product constraints
- Preserve the existing UI, visual design, navigation, and all current feature behavior.
- Do not redesign, remove, rename, replace, or change any feature or user flow.
- Do not make product-scope changes without explicit approval from the owner.
- Bug fixes must be narrowly scoped and must preserve intended behavior.
- Do not modify or overwrite the already-submitted Build 34 or its source commit/tag.
- All work for future builds must happen on separate feature branches and be proposed by pull request. Never push directly to `main`.

## Collaboration
- GitHub is the shared source of truth between ChatGPT and Arena.
- ChatGPT: inspect/audit code, identify risks, review diffs and tests, coordinate changes.
- Arena: implement only approved, narrowly scoped tasks; run available tests; prepare builds and distribution when the required Apple/Expo credentials and build infrastructure are available.
- Each task must state its scope, files changed, tests run, and any remaining risks in its pull request.
- Do not merge a pull request or submit a new App Store build without the owner's approval.

## Build and release
- Target future builds only (Build 35+ unless the owner specifies otherwise).
- Before any TestFlight upload or App Store Connect submission, verify the target app is NovaMeet and the bundle identifier is `com.zola.novameet`.
- Confirm the Apple team, signing, provisioning, build number, and distribution destination before release.
- Never store Apple credentials, API private keys, certificates, provisioning profiles, Supabase secrets, or tokens in this repository or in this file. Use the approved secret manager/build environment.
- If Arena claims it can publish, verify its actual access to the NovaMeet App Store Connect app and its working iOS build pipeline; access to NovaPlaza/NovaControl alone is not proof of NovaMeet access.

## Database safety
- Inspect existing migrations before adding one.
- Coordinate migration numbering; use the next unused number (45+ only after confirming the repository state).
- Never apply production database migrations or destructive data changes without explicit approval.

## Current status
- Repository structure documented in README: Swift iOS app in `ios-novameet/`, Supabase backend in `backend/`, web app in `web-novameet-web/`.
- Build 34 has already been submitted to Apple; leave it untouched.
- This file is a coordination agreement, not authorization to change product behavior or release a build.
