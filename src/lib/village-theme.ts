export type VillageTheme = "light" | "dark" | "system";
export const VILLAGE_THEME_KEY = "lhv-theme";

export function parseVillageTheme(value: unknown): VillageTheme {
  return value === "light" || value === "dark" || value === "system" ? value : "dark";
}

export function resolveVillageTheme(value: VillageTheme, prefersDark: boolean): "light" | "dark" {
  return value === "system" ? (prefersDark ? "dark" : "light") : value;
}

export function readVillageTheme(): VillageTheme {
  if (typeof window === "undefined") return "dark";
  try {
    return parseVillageTheme(window.localStorage.getItem(VILLAGE_THEME_KEY));
  } catch {
    return "dark";
  }
}

export function saveVillageTheme(value: VillageTheme): void {
  if (typeof window === "undefined") return;
  try {
    window.localStorage.setItem(VILLAGE_THEME_KEY, value);
  } catch {
    // Storage can be unavailable in restricted browsers.
  }
}
