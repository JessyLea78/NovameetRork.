import { describe, expect, it } from "vitest";

import { founderReferralURL, isValidFounderReferralCode } from "./founder-referral";

describe("founder referral URL in Chromium", () => {
  it("keeps the referral owner code in the canonical /r/ link", () => {
    const href = founderReferralURL("novameet-j8czgwt.rork.app", "Founder_27");
    const url = new URL(href);
    expect(url.protocol).toBe("https:");
    expect(url.pathname).toBe("/r/founder_27");
    expect(url.pathname.startsWith("/i/")).toBe(false);
  });

  it("matches the server username length and character constraints", () => {
    expect(isValidFounderReferralCode("abc")).toBe(true);
    expect(isValidFounderReferralCode("a".repeat(30))).toBe(true);
    expect(isValidFounderReferralCode("ab")).toBe(false);
    expect(isValidFounderReferralCode("a".repeat(31))).toBe(false);
    expect(isValidFounderReferralCode("bad-name")).toBe(false);
  });
});
