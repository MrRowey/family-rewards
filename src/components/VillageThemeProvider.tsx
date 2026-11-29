"use client";

import { createContext, useContext, useEffect, useSyncExternalStore, type ReactNode } from "react";
import { readVillageTheme, saveVillageTheme, resolveVillageTheme, VILLAGE_THEME_KEY, type VillageTheme } from "@/lib/village-theme";

const ThemeContext = createContext<{ preference: VillageTheme; setPreference: (value: VillageTheme) => void }>({ preference: "dark", setPreference: () => {} });
let sessionPreference: VillageTheme | undefined;
const changeEvent = "village-theme-change";

function getPreference(): VillageTheme {
  return sessionPreference ?? readVillageTheme();
}

function getServerPreference(): VillageTheme { return "dark"; }

function applyTheme(preference: VillageTheme) {
  const dark = typeof window.matchMedia === "function" ? window.matchMedia("(prefers-color-scheme: dark)").matches : true;
  document.documentElement.dataset.villageTheme = resolveVillageTheme(preference, dark);
}

function subscribe(notify: () => void) {
  const sync = () => {
    applyTheme(getPreference());
    notify();
  };
  const storage = (event: StorageEvent) => {
    if (event.key !== null && event.key !== VILLAGE_THEME_KEY) return;
    sessionPreference = undefined;
    sync();
  };
  const media = typeof window.matchMedia === "function" ? window.matchMedia("(prefers-color-scheme: dark)") : null;
  media?.addEventListener?.("change", sync);
  window.addEventListener("storage", storage);
  window.addEventListener(changeEvent, sync);
  return () => {
    media?.removeEventListener?.("change", sync);
    window.removeEventListener("storage", storage);
    window.removeEventListener(changeEvent, sync);
  };
}

function setPreference(value: VillageTheme) {
  sessionPreference = value;
  saveVillageTheme(value);
  applyTheme(value);
  window.dispatchEvent(new Event(changeEvent));
}

export function VillageThemeProvider({ children }: { children: ReactNode }) {
  const preference = useSyncExternalStore(subscribe, getPreference, getServerPreference);
  useEffect(() => {
    applyTheme(getPreference());
  }, []);
  return <ThemeContext.Provider value={{ preference, setPreference }}>{children}</ThemeContext.Provider>;
}

export function useVillageTheme() { return useContext(ThemeContext); }
