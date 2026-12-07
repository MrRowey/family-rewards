"use client";

import React, { useEffect, useState, use, useMemo } from "react";
import { useRouter } from "next/navigation";
import { ArrowLeft, Check, Sparkles, Lock } from "lucide-react";
import AvatarDisplay, { styleProperties } from "@/components/AvatarDisplay";
import { avatarSavePayload } from "@/lib/avatar-save-payload";
import { AVATAR_VARIANT_PRICE } from "@/lib/avatar-catalog";
import { avatarCurrencyName } from "@/lib/avatar-currency-names";
import { useKioskSettings } from "@/hooks/useKioskSettings";

const THEMES = [
  { id: "sprouts", name: "Sprouts", parts: ["animation", "cheeks", "eyes", "mouth", "pattern", "plant", "pot"], colors: ["backgroundColor", "bloomColor", "inkColor", "plantColor", "potColor"] },
  { id: "bottts", name: "Bottts", parts: ["eyes", "head", "mouth", "sides", "texture", "top"], colors: ["backgroundColor", "baseColor"] },
  { id: "botttsNeutral", name: "Bottts Neutral", parts: ["eyes", "mouth", "texture"], colors: ["backgroundColor"] },
  { id: "critters", name: "Critters", parts: ["animation", "body", "cheeks", "eyes", "mouth", "pattern", "top"], colors: ["backgroundColor", "accentColor", "bodyColor", "inkColor"] },
  { id: "voxelBot", name: "Voxel Bot", parts: ["animation", "chest", "eyes", "mouth", "top"], colors: ["backgroundColor", "accentColor", "bodyColor", "glowColor", "screenColor"] },
  { id: "constellation", name: "Constellations", parts: ["animation", "comet", "constellation", "star"], colors: ["backgroundColor", "constellationColor"] },
  { id: "planets", name: "Planets", parts: ["animation", "moons", "planet", "ring", "shade", "star", "surface"], colors: ["backgroundColor", "moonColor", "planetColor"] },
  { id: "adventurer", name: "Heroes", parts: [], colors: ["backgroundColor"] },
  { id: "funEmoji", name: "Emojis", parts: [], colors: ["backgroundColor"] },
] as const;

const PALETTE = ["f8fafc", "1e293b", "4f46e5", "06b6d4", "10b981", "f59e0b", "ef4444", "ec4899", "8b5cf6", "facc15"];
type Config = { frame?: string; flip?: "none" | "horizontal" | "vertical" | "both"; options?: Record<string, string[] | boolean>; baseColor?: string[]; top?: string[]; eyes?: string[] };
const label = (s: string) => s.replace(/Color$/, "").replace(/([a-z])([A-Z])/g, "$1 $2").replace(/^./, c => c.toUpperCase());

export default function AvatarCreatorPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = use(params);
  const router = useRouter();
  const { config: kioskConfig, playSfx } = useKioskSettings();
  const [theme, setTheme] = useState("bottts");
  const [config, setConfig] = useState<Config>({ flip: "none", options: {} });
  const [firstAvatar, setFirstAvatar] = useState<boolean>();
  const [completedChores, setCompletedChores] = useState(0);
  const [error, setError] = useState("");
  const [saving, setSaving] = useState(false);
  const [coins, setCoins] = useState(0);
  const [owned, setOwned] = useState<string[]>([]);
  const [ownedFrames, setOwnedFrames] = useState<string[]>([]);
  const [buying, setBuying] = useState(false);
  const [themeChosen, setThemeChosen] = useState(false);
  const [activeTab, setActiveTab] = useState("eyes");
  const [previewPart, setPreviewPart] = useState<{ component: string; variant: string; first: string } | null>(null);

  useEffect(() => {
    let active = true;
    void (async () => {
      try {
        const response = await fetch(`/api/children/${id}/avatar`);
        if (!response.ok) throw new Error("Could not load this profile.");
        const data = await response.json();
        if (!active) return;
        setFirstAvatar(!data.hasAvatar);
        setThemeChosen(Boolean(data.hasAvatar));
        setTheme(data.theme || "bottts");
        setActiveTab(THEMES.find(t => t.id === (data.theme || "bottts"))?.parts[0] || "colours");
        setConfig(data.config || { flip: "none", options: {} });
        setCompletedChores(data.completedTasksCount || 0);
        setCoins(data.avatarCoins || 0);
        setOwnedFrames(data.unlockedFrames || []);
        setOwned((data.unlockedVariants || []).map((item: { theme: string; component: string; variant: string }) => [item.theme, item.component, item.variant].join(":")));
      } catch (err) { if (active) setError(err instanceof Error ? err.message : "Unable to load avatar."); }
    })();
    return () => { active = false; };
  }, [id]);

  const selected = THEMES.find(t => t.id === theme) || THEMES[1];
  const properties = styleProperties(theme);
  const options = config.options;
  // Explicitly equip the free starter variant for every component, rather than allowing seeded random locked parts.
  const equippedConfig = useMemo<Config>(() => {
    const next: Record<string, string[] | boolean> = { ...config.options };
    for (const [key, descriptor] of Object.entries(properties)) {
      if (key.endsWith("Variant") && descriptor.type === "enum" && descriptor.values?.length && !Array.isArray(next[key])) next[key] = [descriptor.values[0]];
    }
    return { ...config, options: next };
  }, [config, properties]);
  const setOption = (key: string, value: string[] | boolean) => {
    setPreviewPart(null);
    setConfig(previous => ({ ...previous, options: { ...previous.options, [key]: value } }));
    playSfx("click");
  };
  const chooseVariant = async (component: string, variant: string, first: string) => {
    const key = [theme, component, variant].join(":");
    if (variant === first || owned.includes(key)) { setOption(component, [variant]); return; }
    if (firstAvatar) { setError("Save your first avatar with the free parts before buying extras."); return; }
    if (buying || saving || firstAvatar === undefined) return;
    if (coins < AVATAR_VARIANT_PRICE) { setError(`Not enough ${avatarCurrencyName(theme)} yet.`); return; }

    setBuying(true);
    setError("");
    try {
      const response = await fetch("/api/kiosk/avatar/purchase", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ childId: id, theme, component, variant }) });
      const result = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(result.error || "Purchase failed.");
      setCoins(result.avatarCoins);
      setOwned(previous => [...previous, key]);
      setOption(component, [variant]);
      setPreviewPart(null);
    } catch (err) { setError(err instanceof Error ? err.message : "Purchase failed."); }
    finally { setBuying(false); }
  };
  const previewConfig = previewPart ? { ...equippedConfig, options: { ...equippedConfig.options, [previewPart.component]: [previewPart.variant] } } : equippedConfig;
  const save = async () => {
    if (firstAvatar === undefined || !themeChosen || saving || buying || previewPart) return;
    setSaving(true);
    setError("");
    try {
      const response = await fetch(firstAvatar ? "/api/kiosk/avatar" : `/api/children/${id}/avatar`, {
        method: firstAvatar ? "POST" : "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(avatarSavePayload(firstAvatar, id, theme, equippedConfig)),
      });
      const result = await response.json().catch(() => ({}));
      if (!response.ok) throw new Error(result.error || "Could not save your avatar.");
      playSfx("success");
      router.replace(`/kid/${encodeURIComponent(id)}`);
    } catch (err) { setError(err instanceof Error ? err.message : "Could not save your avatar."); }
    finally { setSaving(false); }
  };

  return <main data-reduced-motion={kioskConfig.reducedMotion} data-large-kiosk-text={kioskConfig.largeKioskText} className="village-kiosk min-h-screen bg-village-base text-village-text p-4 sm:p-6">
    <header className="flex flex-wrap items-center justify-between gap-3 border-b border-village-focus pb-5">
      <button type="button" disabled={buying || saving} onClick={() => firstAvatar ? router.replace("/") : router.back()} className="min-h-12 rounded-2xl border border-village-focus px-4 flex items-center gap-2"><ArrowLeft size={18}/> Back</button>
      <div className="text-center"><h1 className="font-black text-xl flex items-center gap-2"><Sparkles className="text-village-star"/> Avatar Dressing Room</h1><p className="text-village-muted text-xs">{completedChores} chores completed · 🪙 {coins} {avatarCurrencyName(theme, coins)}</p></div>
      <button type="button" onClick={() => void save()} disabled={saving || buying || !!previewPart || firstAvatar === undefined || !themeChosen} className="min-h-12 rounded-2xl bg-village-primary text-village-on-primary hover:bg-village-primary-hover px-5 font-bold disabled:opacity-50 flex items-center gap-2"><Check size={18}/>{saving ? "Saving..." : firstAvatar ? "Save my first avatar" : "Equip Look"}</button>
    </header>
    
    <div className="w-full max-w-[1600px] mx-auto grid grid-cols-1 lg:grid-cols-12 gap-5 pt-5">
      <section className="lg:col-span-4 lg:sticky lg:top-5 lg:self-start rounded-3xl bg-village-card border border-village-focus p-5 flex flex-col items-center gap-5">
        <div className="w-64 aspect-square max-w-full rounded-3xl border-4 border-village-focus bg-village-base p-4 flex items-center justify-center">
          <AvatarDisplay theme={theme} seed={id} config={JSON.stringify(previewConfig)} size={200}/>
        </div>
        <h2 className="text-lg font-black">{selected.name}</h2>
        {previewPart && <div className="w-full rounded-2xl border border-village-border bg-village-card text-village-text p-3 flex flex-col items-center gap-2">
          <h2 className="text-base font-black"><output>Buy {label(previewPart.variant)}?</output></h2>
          <p className="text-village-star font-bold">🔒 {AVATAR_VARIANT_PRICE} {avatarCurrencyName(theme, AVATAR_VARIANT_PRICE)} · You have {coins}</p>
          {coins >= AVATAR_VARIANT_PRICE && <p className="text-sm">After buying: {coins - AVATAR_VARIANT_PRICE} {avatarCurrencyName(theme, coins - AVATAR_VARIANT_PRICE)}</p>}
          {error && <p role="alert" className="text-village-danger text-sm">{error}</p>}
          <button type="button" disabled={buying || saving || firstAvatar === undefined || firstAvatar || coins < AVATAR_VARIANT_PRICE} onClick={() => void chooseVariant(previewPart.component, previewPart.variant, previewPart.first)} className="w-full min-h-12 rounded-xl bg-village-primary text-village-on-primary hover:bg-village-primary-hover font-bold disabled:opacity-50">{buying ? "Unlocking..." : firstAvatar ? "Save your starter avatar first" : coins < AVATAR_VARIANT_PRICE ? `Not enough ${avatarCurrencyName(theme)}` : "Buy"}</button>
          <button type="button" disabled={buying || saving || firstAvatar === undefined} onClick={() => { setPreviewPart(null); setError(""); }} className="w-full min-h-12 rounded-xl border border-village-focus">Cancel</button>
        </div>}

        {firstAvatar === true ? <>
          <p className="text-sm text-village-text text-center">Choose your first avatar theme. After saving, only a parent can change it in the Parent Hub.</p>
          <div className="flex flex-wrap justify-center gap-2">
            {THEMES.filter(t => !["adventurer", "funEmoji"].includes(t.id)).map(t =>
              <button type="button" key={t.id} aria-pressed={themeChosen && theme === t.id} disabled={buying || saving || firstAvatar === undefined} onClick={() => { setPreviewPart(null); setThemeChosen(true); setTheme(t.id); setConfig({ flip: "none", options: {} }); setActiveTab(t.parts[0] || "colours"); playSfx("click"); }}
                className={`min-h-12 rounded-xl px-4 text-sm font-bold border ${themeChosen && theme === t.id ? "bg-village-primary text-village-on-primary border-village-focus" : "bg-village-base border-village-border hover:bg-village-hover"}`}>{t.name}</button>
            )}
          </div>
        </> : null}
      </section>
      <section className="lg:col-span-8 min-w-0 rounded-3xl bg-village-card border border-village-focus p-5 space-y-5">
        {!themeChosen ? <output className="block text-village-muted">{firstAvatar === undefined ? "Loading avatar…" : "Choose a theme to start customising."}</output> : <>
        {error && !previewPart && <p role="alert" className="text-sm font-semibold text-village-danger">{error}</p>}
        <nav aria-label="Avatar customisation categories" className="flex flex-nowrap gap-2 overflow-x-auto overscroll-x-contain border-b border-village-focus pb-4 [scrollbar-width:thin] [-webkit-overflow-scrolling:touch]">
          {selected.parts.map(part => <button type="button" key={part} aria-pressed={activeTab === part} disabled={buying || saving || firstAvatar === undefined} onClick={() => { setPreviewPart(null); setActiveTab(part); }}
            className={`min-h-11 shrink-0 whitespace-nowrap rounded-xl border px-4 text-sm font-bold ${activeTab === part ? "bg-village-primary text-village-on-primary border-village-focus" : "border-village-border bg-village-base hover:bg-village-hover"}`}>{label(part)}</button>)}
          <button type="button" aria-pressed={activeTab === "colours"} disabled={buying || saving || firstAvatar === undefined} onClick={() => { setPreviewPart(null); setActiveTab("colours"); }} className={`min-h-11 shrink-0 whitespace-nowrap rounded-xl border px-4 text-sm font-bold ${activeTab === "colours" ? "bg-village-primary text-village-on-primary border-village-focus" : "border-village-border bg-village-base hover:bg-village-hover"}`}>Colours</button>
          <button type="button" aria-pressed={activeTab === "frames"} disabled={buying || saving || firstAvatar === undefined} onClick={() => { setPreviewPart(null); setActiveTab("frames"); }} className={`min-h-11 shrink-0 whitespace-nowrap rounded-xl border px-4 text-sm font-bold ${activeTab === "frames" ? "bg-village-primary text-village-on-primary border-village-focus" : "border-village-border bg-village-base hover:bg-village-hover"}`}>Milestone Frames</button>
          <button type="button" aria-pressed={activeTab === "flip"} disabled={buying || saving || firstAvatar === undefined} onClick={() => { setPreviewPart(null); setActiveTab("flip"); }} className={`min-h-11 shrink-0 whitespace-nowrap rounded-xl border px-4 text-sm font-bold ${activeTab === "flip" ? "bg-village-primary text-village-on-primary border-village-focus" : "border-village-border bg-village-base hover:bg-village-hover"}`}>Flip</button>
        </nav>
        {activeTab === "frames" && <div>
          <h2 className="font-black mb-2">Exclusive milestone frames</h2>
          <p className="mb-3 text-sm text-village-muted">Reach level 10, 20, 30 and beyond to unlock permanent avatar halos.</p>
          <div className="flex flex-wrap gap-2">
            {[{ id: "", name: "No frame" }, ...ownedFrames.map(frame => ({ id: frame, name: `Level ${frame.split("-")[1]} Halo` }))].map(frame =>
              <button type="button" key={frame.id} disabled={buying || saving || firstAvatar === undefined} aria-pressed={(config.frame || "") === frame.id} onClick={() => setConfig(previous => ({ ...previous, frame: frame.id || undefined }))}
                className={`min-h-11 rounded-xl border px-4 text-sm ${(config.frame || "") === frame.id ? "border-village-star bg-village-card" : "border-village-border bg-village-base hover:bg-village-hover"}`}>{frame.name}</button>
            )}
          </div>
        </div>}
        {activeTab === "flip" && <div><h2 className="font-black mb-3">Flip your avatar</h2><div className="flex flex-wrap gap-2">
          {(["none", "horizontal", "vertical", "both"] as const).map(value =>
            <button type="button" key={value} disabled={buying || saving || firstAvatar === undefined} aria-pressed={(config.flip || "none") === value} onClick={() => setConfig(prev => ({ ...prev, flip: value }))}
              className={`min-h-12 rounded-xl border px-4 capitalize ${(config.flip || "none") === value ? "bg-village-primary text-village-on-primary border-village-focus" : "border-village-border hover:bg-village-hover"}`}>{value}</button>
          )}
        </div></div>}
        {selected.parts.filter(part => part === activeTab).map(part => {
          const key = Object.keys(properties).find(k => k.toLowerCase() === (part + "Variant").toLowerCase() || k.toLowerCase() === part.toLowerCase());
          if (!key) return null;
          const schema = properties[key];
          if (schema.type === "boolean") return <div key={part} className="flex items-center justify-between"><label htmlFor="avatar-option-toggle" className="font-bold">{label(part)}</label><input id="avatar-option-toggle" disabled={buying || saving || firstAvatar === undefined} type="checkbox" checked={options?.[key] === true} onChange={e => setOption(key, e.target.checked)} className="w-6 h-6 accent-village-primary"/></div>;
          const choices = schema.values || [];
          if (!choices.length) return null;
          return <div key={part}><h3 className="font-bold text-sm mb-2">{label(part)}</h3><div className="grid grid-cols-2 sm:grid-cols-3 xl:grid-cols-5 2xl:grid-cols-6 gap-3">
            {choices.map(choice => {
              const locked = choice !== choices[0] && !owned.includes([theme, key, choice].join(":"));
              const active = (Array.isArray(options?.[key]) ? options?.[key][0] : choices[0]) === choice;
              const thumbnailConfig: Config = {
                ...equippedConfig,
                options: { ...equippedConfig.options, [key]: [choice] },
              };
              return <button type="button" key={choice} aria-pressed={active || (previewPart?.component === key && previewPart.variant === choice)}
                aria-label={`${label(choice)}${locked ? `, locked, ${AVATAR_VARIANT_PRICE} ${avatarCurrencyName(theme, AVATAR_VARIANT_PRICE)}` : ", available"}`}
                onClick={() => {
                  setError("");
                  if (!locked) { setOption(key, [choice]); return; }
                  setPreviewPart(null);
                  if (firstAvatar) { setError("Save your starter avatar before buying extras."); return; }
                  if (coins < AVATAR_VARIANT_PRICE) {
                    setError(`Need ${AVATAR_VARIANT_PRICE} ${avatarCurrencyName(theme, AVATAR_VARIANT_PRICE)} · You have ${coins}`);
                    return;
                  }
                  setPreviewPart({ component: key, variant: choice, first: choices[0] });
                }}
                disabled={buying || saving || firstAvatar === undefined}
                className={`relative flex w-full min-w-0 flex-col items-center gap-2 rounded-2xl border p-2 text-center text-xs transition-colors focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-village-focus ${previewPart?.component === key && previewPart.variant === choice ? "border-village-primary bg-village-hover" : active ? "border-village-focus bg-village-hover" : "border-village-border bg-village-base hover:border-village-focus"}`}>
                <span className="relative flex aspect-square w-20 max-w-full items-center justify-center rounded-xl bg-village-hover">
                  <AvatarDisplay theme={theme} seed={id} config={JSON.stringify(thumbnailConfig)} size={76} className={locked ? "grayscale" : ""}/>
                  {locked && <span className="absolute right-0.5 top-0.5 rounded-full bg-village-base p-1 text-village-star"><Lock size={13}/></span>}
                </span>
                <span className="max-w-full break-words font-semibold">{label(choice)}</span>
                <span className={locked ? "font-bold text-village-star" : "text-village-success"}>{locked ? `${AVATAR_VARIANT_PRICE} 🪙` : active ? "Equipped" : "Owned / Free"}</span>
              </button>;
            })}
          </div></div>;
        })}
        {activeTab === "colours" && <h2 className="font-black text-lg">Colours</h2>}
        {(activeTab === "colours" ? selected.colors : []).map(color => {
          const key = Object.keys(properties).find(k => k.toLowerCase() === color.toLowerCase());
          if (!key) return null;
          const value = Array.isArray(options?.[key]) ? options?.[key][0] : "";
          return <div key={color}><h3 className="font-bold text-sm mb-2">{label(color)}</h3><div className="flex flex-wrap gap-2">
            {PALETTE.map(hex => <button type="button" key={hex} disabled={buying || saving || firstAvatar === undefined} aria-label={`${label(color)} #${hex}`} aria-pressed={value === hex} onClick={() => setOption(key, [hex])} style={{ backgroundColor: `#${hex}` }}
              className={`w-11 h-11 rounded-xl border-2 ${value === hex ? "border-village-border ring-2 ring-village-focus ring-offset-2 ring-offset-village-card" : "border-village-border"}`}/>)}
          </div></div>;
        })}
        </>}
      </section>
    </div>
  </main>;
}
