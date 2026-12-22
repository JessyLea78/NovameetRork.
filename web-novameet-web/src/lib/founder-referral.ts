// Keep fallback-page validation aligned with the authoritative server rule in
// migration 54: usernames are lowercase ASCII letters, digits, underscore or dot;
// length 3–30. This is only URL hygiene, never an authorization check.
export function isValidFounderReferralCode(code: string): boolean {
  return /^[a-z0-9_.]{3,30}$/.test(code.toLowerCase());
}

export function founderReferralURL(host: string, code: string): string {
  return `https://${host}/r/${encodeURIComponent(code.trim().toLowerCase())}`;
}
