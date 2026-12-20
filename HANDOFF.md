# NovaMeet — coordination handoff

## Non-negotiable product constraints
- Preserve the existing UI, visual design, navigation, and all current feature behavior.
- Do not redesign, remove, rename, replace, or change any feature or user flow.
- Do not make product-scope changes without explicit approval from the owner.
- Bug fixes must be narrowly scoped and must preserve intended behavior.
- Do not modify the existing App Store release or its source commit/tag.
- All future code work must happen on separate feature branches and be proposed by pull request. Never push directly to `main`.

## Collaboration
- GitHub is the shared source of truth between ChatGPT and Arena.
- ChatGPT: inspect/audit code, identify risks, review diffs and tests, coordinate changes.
- Arena: implement the owner's approved feature corrections and bug fixes, run available tests, and prepare a reviewable update.
- Each task must state its scope, files changed, tests run, and any remaining risks in its pull request.
- Do not merge a pull request or submit a new App Store build without the owner's approval.

## Verified app identity and build status (16 Dec 2026)
- App Store app name: NovaMeet (a4063e).
- Actual App Store bundle identifier: `app.rork.vfshalqd7dzrrfyc7qzi1`.
- Do not use `com.zola.novameet`; it is not the bundle identifier of the published app.
- The owner confirms the current Rork/TestFlight working version is **1.0.4, Build 35**. Treat Build 35 as the current TestFlight reference.
- Apple build metadata supplied by the owner identifies **version 1.0.3, build 21** as Validated (uploaded 15 Dec 2026). This is a separate build record and must not be confused with the current TestFlight Build 35.
- **No date for Build 36 or any future build has been approved by the owner. Do not schedule or assume 8 Jan 2027, or any other date.**
- The current objective is to prepare the next NovaMeet app update by correcting and completing the requested existing features. First identify the outstanding corrections, implement them on a separate feature branch, and report the changes and test results for owner review.
- Do not consume Rork credits, start a build, upload to TestFlight, or submit to the App Store without the owner's explicit approval.
- Never assume an older build is attached to a particular App Store version without checking the version's Build field in App Store Connect.
- Before any TestFlight upload or App Store submission, verify the target app is NovaMeet and the bundle identifier is exactly `app.rork.vfshalqd7dzrrfyc7qzi1`.
- Confirm the Apple team, signing, provisioning, build number, and distribution destination before release.
- Never store Apple credentials, API private keys, certificates, provisioning profiles, Supabase secrets, or tokens in this repository or in this file. Use the approved secret manager/build environment.
- Arena must verify its actual access to the NovaMeet App Store Connect app and its working iOS build pipeline; access to NovaPlaza/NovaControl alone is not proof of NovaMeet access.

## Database safety
- Inspect existing migrations before adding one.
- Coordinate migration numbering; use the next unused number only after confirming the repository state.
- Never apply production database migrations or destructive data changes without explicit approval.
- The target NovaMeet Supabase project must be positively verified before any database operation. Do not run NovaMeet SQL against the NovaPlaza Supabase project.

## Current status
- Repository structure documented in README: Swift iOS app in `ios-novameet/`, Supabase backend in `backend/`, web app in `web-novameet-web/`.
- The current working TestFlight reference is **1.0.4 (Build 35)**, per the owner.
- This file is a coordination agreement, not authorization to change product behavior beyond the requested corrections, apply production migrations, build, upload, or release.
