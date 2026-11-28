import { describe, expect, it } from "vitest";
import { parseVillageTheme, resolveVillageTheme, readVillageTheme } from "../lib/village-theme";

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
