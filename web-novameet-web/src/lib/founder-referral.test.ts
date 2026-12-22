import { describe, expect, it } from "vitest";

import { founderReferralURL, isValidFounderReferralCode } from "./founder-referral";

describe("founder referral links", () => {
  it("accepts a normalized username in the same range as the server", () => {
    expect(isValidFounderReferralCode("founder_2")).toBe(true);
    expect(isValidFounderReferralCode("a".repeat(30))).toBe(true);
    expect(isValidFounderReferralCode(" A.B_2 ".trim().toLowerCase())).toBe(true);
  });

  it("rejects usernames shorter or longer than the server accepts", () => {
    expect(isValidFounderReferralCode("ab")).toBe(false);
    expect(isValidFounderReferralCode("a".repeat(31))).toBe(false);
  });

  it("rejects unsupported characters", () => {
    expect(isValidFounderReferralCode("founder-name")).toBe(false);
    expect(isValidFounderReferralCode("founder/name")).toBe(false);
  });

  it("builds the canonical HTTPS /r/ URL without conflating /i/", () => {
    expect(founderReferralURL("novameet-j8czgwt.rork.app", " Founder_2 "))
      .toBe("https://novameet-j8czgwt.rork.app/r/founder_2");
    expect(founderReferralURL("example.test", "founder_2")).not.toContain("/i/");
  });
});
