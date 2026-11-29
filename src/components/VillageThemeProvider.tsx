"use client";

import { createContext, useContext, useEffect, useState, type ReactNode } from "react";
import { readVillageTheme, saveVillageTheme, resolveVillageTheme, VILLAGE_THEME_KEY, type VillageTheme } from "@/lib/village-theme";

const ThemeContext = createContext<{ preference: VillageTheme; setPreference: (value: VillageTheme) => void }>({ preference: "dark", setPreference: () => {} });

function applyTheme(preference: VillageTheme) {
  const dark = typeof window.matchMedia === "function" ? window.matchMedia("(prefers-color-scheme: dark)").matches : true;
  document.documentElement.dataset.villageTheme = resolveVillageTheme(preference, dark);
}

export function VillageThemeProvider({ children }: { children: ReactNode }) {
  const [preference, setCurrent] = useState<VillageTheme>("dark");
  useEffect(() => {
    let current = readVillageTheme();
    setCurrent(current);
    applyTheme(current);
    const media = typeof window.matchMedia === "function" ? window.matchMedia("(prefers-color-scheme: dark)") : null;
    const sync = () => applyTheme(current);
    const storage = (event: StorageEvent) => {
      if (event.key !== null && event.key !== VILLAGE_THEME_KEY) return;
      current = readVillageTheme();
      setCurrent(current);
      sync();
    };
    const local = (event: Event) => { current = (event as CustomEvent<VillageTheme>).detail; sync(); };
    media?.addEventListener?.("change", sync);
    window.addEventListener("storage", storage);
    window.addEventListener("village-theme-change", local);
    return () => {
      media?.removeEventListener?.("change", sync);
      window.removeEventListener("storage", storage);
      window.removeEventListener("village-theme-change", local);
    };
  }, []);
  function setPreference(value: VillageTheme) {
    saveVillageTheme(value);
    setCurrent(value);
    applyTheme(value);
    window.dispatchEvent(new CustomEvent("village-theme-change", { detail: value }));
  }
  return <ThemeContext.Provider value={{ preference, setPreference }}>{children}</ThemeContext.Provider>;
}

export function useVillageTheme() { return useContext(ThemeContext); }
