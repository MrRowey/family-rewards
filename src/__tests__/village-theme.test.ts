import { runInNewContext } from "node:vm";
import { describe, expect, it } from "vitest";
import { parseVillageTheme, resolveVillageTheme, readVillageTheme, VILLAGE_THEME_BOOTSTRAP } from "../lib/village-theme";

describe("Cosy Family theme preferences", () => {
  it("accepts supported preferences and defaults to dark", () => {
    for (const value of ["light", "dark", "system"] as const) {
      expect(parseVillageTheme(value)).toBe(value);
    }
    for (const value of [null, undefined, "", "invalid", 42]) {
      expect(parseVillageTheme(value)).toBe("dark");
    }
  });
  it("resolves system preferences without overriding explicit choices", () => {
    expect(resolveVillageTheme("system", true)).toBe("dark");
    expect(resolveVillageTheme("system", false)).toBe("light");
    expect(resolveVillageTheme("light", true)).toBe("light");
    expect(resolveVillageTheme("dark", false)).toBe("dark");
  });
  it("has a safe server-side default", () => {
    expect(readVillageTheme()).toBe("dark");
  });
});

describe("first-paint theme bootstrap", () => {
  it.each([["light", true, "light"], ["dark", false, "dark"], ["system", true, "dark"], ["system", false, "light"], ["invalid", false, "dark"], [null, false, "dark"]])("resolves %s with OS dark=%s", (preference, dark, expected) => {
    let actual = "";
    runInNewContext(VILLAGE_THEME_BOOTSTRAP, { localStorage: { getItem: () => preference }, matchMedia: () => ({ matches: dark }), document: { documentElement: { setAttribute: (_key: string, value: string) => { actual = value; } } } });
    expect(actual).toBe(expected);
  });
  it("falls back to dark when storage is denied", () => {
    let actual = "";
    runInNewContext(VILLAGE_THEME_BOOTSTRAP, { localStorage: { getItem: () => { throw new Error("denied"); } }, document: { documentElement: { setAttribute: (_key: string, value: string) => { actual = value; } } } });
    expect(actual).toBe("dark");
  });
});
