"""Contrat de validation d'un profil de provisioning iOS distribué."""
from __future__ import annotations

import plistlib

APP_GROUP_ENTITLEMENT = "com.apple.security.application-groups"
TEAM_ENTITLEMENT = "com.apple.developer.team-identifier"


def decode_profile(content: bytes) -> dict:
    """Décode la plist incluse dans le CMS d'un .mobileprovision."""
    start = content.find(b"<?xml")
    end = content.find(b"</plist>")
    if start < 0 or end < 0:
        raise ValueError("profil provisioning illisible: plist XML absente")
    try:
        result = plistlib.loads(content[start:end + len(b"</plist>")])
    except Exception as exc:
        raise ValueError("profil provisioning illisible: plist XML invalide") from exc
    if not isinstance(result, dict):
        raise ValueError("profil provisioning illisible: racine plist invalide")
    return result


def profile_contract_errors(content: bytes, *, bundle_id: str, team_id: str,
                            app_group: str) -> list[str]:
    """Renvoie les écarts au contrat signé, sans accepter les wildcard IDs."""
    profile = decode_profile(content)
    entitlements = profile.get("Entitlements", {})
    errors: list[str] = []
    expected_app_id = f"{team_id}.{bundle_id}"
    if entitlements.get("application-identifier") != expected_app_id:
        errors.append("application-identifier mismatch")
    if team_id not in profile.get("TeamIdentifier", []):
        errors.append("TeamIdentifier mismatch")
    if entitlements.get(TEAM_ENTITLEMENT) != team_id:
        errors.append("team entitlement mismatch")
    if app_group not in entitlements.get(APP_GROUP_ENTITLEMENT, []):
        errors.append("App Group mismatch")
    if entitlements.get("get-task-allow") is not False:
        errors.append("get-task-allow must be false")
    if profile.get("ProvisionedDevices") or profile.get("ProvisionsAllDevices"):
        errors.append("profile is not App Store distribution")
    return errors
