#!/usr/bin/env python3
"""Static integration guards for the iOS referral flow (no Xcode/Supabase access)."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

def source(path: str) -> str:
    return (ROOT / path).read_text()

def section(text: str, start: str, end: str) -> str:
    assert start in text and end in text, f"missing source boundaries: {start} / {end}"
    return text.split(start, 1)[1].split(end, 1)[0]

root = source("ios-novameet/NovaMeet/App/RootView.swift")
route = section(root, "private func route(_ url: URL)", "private func revealApp()")
assert "NovaLinks.referralCode(from: url)" in route
assert "if session.accountId == nil" in route and "session.stageReferral(referral)" in route
assert "Aucun compteur n’a été modifié" in route
assert root.count("session.stageReferral(referral)") == 2, "cold/deep-link and in-app link handlers must both stage"
print("PASS: referral deep links are separated and staged only before sign-in")

links = source("ios-novameet/NovaMeet/Core/NovaLinks.swift")
assert "https://\\(Supa.webHost)/r/\\(clean)" in links
assert "^[A-Za-z0-9_.]{3,30}$" in links
assert "parts[0] == \"r\"" in links and "parts[0] == \"i\"" in links
print("PASS: personal /r links are validated and distinct from /i invitations")

session = source("ios-novameet/NovaMeet/Core/AppSession.swift")
stage = section(session, "func stageReferral(_ code: String)", "/// Gets a fresh server-bound intent")
assert "(3...30).contains(clean.count)" in stage
assert "pendingReferral = clean" in stage and "pendingReferralIntent = nil" in stage
prepare = section(session, "private func prepareReferralIntentForAccountCreation()", "/// For OAuth providers")
assert "if let existingIntent = pendingReferralIntent { return existingIntent }" in prepare
assert "FoundersAPI.startReferralIntent(username: code)" in prepare
signup = section(session, "func signUp(_ input: SignUpInput)", "func resendConfirmation")
assert signup.index("prepareReferralIntentForAccountCreation()") < signup.index("Supa.auth.signUp(")
assert 'userMetadata["novameet_referral_intent"]' in signup
assert "pendingReferralIntent = nil" in signup
print("PASS: staged intent persists, is reused, and is attached before email signup")

oauth = section(session, "func signInWithOAuth(_ provider: Provider", "// Sign in with Apple")
assert oauth.index("prepareReferralIntentForAccountCreation()") < oauth.index("Supa.auth.signInWithOAuth(")
apple = section(session, "func completeApple(", "// MARK: - Sign out / delete")
assert apple.index("prepareReferralIntentForAccountCreation()") < apple.index("Supa.auth.signInWithIdToken(")
assert "FoundersAPI.claimReferralIntent(intent)" in session
assert "private func settleReferral()" in session
assert "guard accountId != nil" in section(session, "private func settleReferral()", "// MARK: - Email / password")
assert "pendingReferralIntent = nil" in section(session, "func signOut(", "private func rememberCurrentAccount")
print("PASS: OAuth/Apple intent precedes auth; post-auth claim is account-bound; sign-out clears it")

board = source("ios-novameet/NovaMeet/Founders/FounderReferralBoard.swift")
view = source("ios-novameet/NovaMeet/Founders/ReferralView.swift")
assert "NovaLinks.referral(username)" in board
assert "roles.hasFounderReferral" in view
api = source("ios-novameet/NovaMeet/Founders/FoundersAPI.swift")
assert '.rpc("start_referral_intent"' in api and '.rpc("claim_referral_intent"' in api
print("PASS: founder-only board creates the personal URL and calls the migration 54 RPCs")
