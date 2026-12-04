import { createElement } from "react";
import { renderToStaticMarkup } from "react-dom/server";
import { describe, expect, it } from "vitest";
import { CompactXpProgress } from "./CompactXpProgress";

describe("profile progression display", () => {
  it("shows remaining XP and themed wallet and reward labels", () => {
    const html = renderToStaticMarkup(createElement(CompactXpProgress, {
      progress: { level: 2, current: 30, required: 100, percent: 30 },
      avatarCoins: 1,
      theme: "sprouts",
      rules: { xpMinMultiplier: 5, xpMaxMultiplier: 8, coinsPerLevel: 25, coinsPerAchievement: 10, milestoneBonusCoins: 50 },
    }));
    expect(html).toContain("70 XP remaining");
    expect(html).toContain("1 Seed");
    expect(html).toContain("25 Seeds");
    expect(html).toContain("10 Seeds");
  });
  it("clamps remaining XP to zero", () => {
    const html = renderToStaticMarkup(createElement(CompactXpProgress, {
      progress: { level: 2, current: 120, required: 100, percent: 120 },
      avatarCoins: 0,
      theme: "bottts",
    }));
    expect(html).toContain("0 XP remaining");
    expect(html).toContain("0 Cogs");
  });
});
