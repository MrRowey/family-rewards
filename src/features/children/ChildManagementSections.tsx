"use client";

import { useState } from "react";
import AvatarDisplay from "@/components/AvatarDisplay";
import { CreateDialog } from "@/features/admin/CreateDialog";
import type React from "react";

import type { NavigationMenu, ChildProfile } from "@/features/admin/types";

interface ChildManagementSectionsProps {
  activeMenu: NavigationMenu;
  householdChildren: ChildProfile[];
  childName: string;
  setChildName: (value: string) => void;
  childAvatar: string;
  setChildAvatar: (value: string) => void;
  childDob: string;
  setChildDob: (value: string) => void;
  adjustChildId: string;
  setAdjustChildId: (value: string) => void;
  adjustAmount: string;
  setAdjustAmount: (value: string) => void;
  adjustReason: string;
  setAdjustReason: (value: string) => void;
  handleCreateChild: (event: React.FormEvent) => Promise<void>;
  handleAdjustStars: (event: React.FormEvent) => Promise<void>;
}

export function ChildManagementSections({ activeMenu, householdChildren, childName, setChildName, childAvatar, setChildAvatar, childDob, setChildDob, adjustChildId, setAdjustChildId, adjustAmount, setAdjustAmount, adjustReason, setAdjustReason, handleCreateChild, handleAdjustStars }: ChildManagementSectionsProps) {
  const [adjusting, setAdjusting] = useState(false);
  const [themeSelections, setThemeSelections] = useState<Record<string, string>>({});
  const [themeSaving, setThemeSaving] = useState<string | null>(null);
  const [themeMessages, setThemeMessages] = useState<Record<string, string>>({});
  const themes = [
    ["sprouts", "Sprouts"], ["bottts", "Bottts"], ["botttsNeutral", "Bottts Neutral"],
    ["critters", "Critters"], ["voxelBot", "Voxel Bot"], ["constellation", "Constellations"], ["planets", "Planets"],
  ];
  const changeTheme = async (id: string, theme: string) => {
    if (themeSaving || !themes.some(([value]) => value === theme)) return;
    if (!window.confirm("Change avatar theme and reset customisation?")) return;
    setThemeSaving(id);
    setThemeMessages(old => ({ ...old, [id]: "" }));
    try {
      const response = await fetch("/api/children/" + id + "/avatar", { method: "PATCH", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ theme, config: { flip: "none", options: {} } }) });
      if (!response.ok) throw new Error((await response.json().catch(() => ({}))).error || "Theme change failed.");
      setThemeMessages(old => ({ ...old, [id]: "Theme saved. Refreshing profile…" }));
      window.location.reload();
    } catch (error) {
      setThemeMessages(old => ({ ...old, [id]: error instanceof Error ? error.message : "Theme change failed. Please try again." }));
    } finally { setThemeSaving(null); }
  };
  const [modeOverrides, setModeOverrides] = useState<Record<string, string>>({});
  const [modeSaving, setModeSaving] = useState<string | null>(null);
  const [modeMessage, setModeMessage] = useState("");
  async function saveKioskMode(childId: string, kioskMode: string) {
    setModeSaving(childId);
    setModeMessage("");
    try {
      const response = await fetch("/api/parent/children/kiosk-mode", { method: "PATCH", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ childId, kioskMode }) });
      if (!response.ok) throw new Error("Could not save display preference.");
      setModeOverrides((old) => ({ ...old, [childId]: kioskMode }));
      setModeMessage("Display preference saved.");
    } catch { setModeMessage("Could not save display preference. Please try again."); }
    finally { setModeSaving(null); }
  }
  const selectedChild = householdChildren.find((child) => child.id === adjustChildId);
  const adjustment = Number(adjustAmount);
  return <>
{/* 9. CHILD PROFILES */}
          {activeMenu === "user_children" && (
            <div className="space-y-5">
              <CreateDialog label="Add Child">
              <form onSubmit={handleCreateChild} className="space-y-4">
                <div>
                  <label htmlFor="a11y-parent-page-tsx-16" className="block text-xs font-bold text-village-muted mb-1">Name</label>
                  <input id="a11y-parent-page-tsx-16"
                    type="text"
                    value={childName}
                    onChange={(e) => setChildName(e.target.value)}
                    required
                    placeholder="Full name"
                    className="w-full bg-village-base border border-village-border p-3 rounded-2xl text-xs text-village-text"
                  />
                </div>
                <div>
                  <label htmlFor="a11y-parent-page-tsx-17" className="block text-xs font-bold text-village-muted mb-1">Avatar Emoji</label>
                  <input id="a11y-parent-page-tsx-17"
                    type="text"
                    value={childAvatar}
                    onChange={(e) => setChildAvatar(e.target.value)}
                    className="w-full bg-village-base border border-village-border p-3 rounded-2xl text-xs text-center text-xl"
                  />
                </div>
                <div>
                  <label htmlFor="a11y-parent-page-tsx-18" className="block text-xs font-bold text-village-muted mb-1">Date of Birth</label>
                  <input id="a11y-parent-page-tsx-18"
                    type="date"
                    value={childDob}
                    onChange={(e) => setChildDob(e.target.value)}
                    required
                    className="w-full bg-village-base border border-village-border p-3 rounded-2xl text-xs text-village-text"
                  />
                </div>
                <button
                  type="submit"
                  className="w-full bg-village-primary hover:bg-village-primary-hover font-black py-3 rounded-2xl text-xs text-village-on-primary shadow-lg shadow-indigo-600/30 transition min-h-[46px]"
                >
                  Save Child Profile
                </button>
              </form>
              </CreateDialog>

              <div className="lg:col-span-2 space-y-4">
                <output className="block text-sm text-village-text">{modeMessage}</output>
                <h3 className="font-black text-lg text-village-text">Registered Profiles ({householdChildren.length})</h3>
                <output className="block text-sm text-village-text">{modeMessage}</output>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-4">
                  {householdChildren.map((child) => (
                    <div key={child.id} className="bg-village-card backdrop-blur-xl border border-village-border p-6 rounded-3xl flex flex-col gap-4 shadow-xl">
                      <div className="flex items-center gap-4">
                        {child.avatarConfig ? (
                          <AvatarDisplay theme={child.avatarTheme} config={child.avatarConfig} seed={child.id} fallbackEmoji={child.avatar} size={48} />
                        ) : <span className="text-4xl">{child.avatar}</span>}
                        <div>
                          <h4 className="font-black text-base text-village-text">{child.name}</h4>
                          <p className="text-xs text-village-star font-black mt-0.5">⭐ {child.stars} Stars</p>
                        </div>
                      </div>
                      <div className="flex flex-col gap-2">
                        {child.avatarConfig && <div className="space-y-2">
                          <label className="block text-sm text-village-text">Avatar theme
                            <select aria-label={`Avatar theme for ${child.name}`} value={themeSelections[child.id] ?? child.avatarTheme ?? ""} disabled={themeSaving !== null} onChange={e => setThemeSelections(old => ({ ...old, [child.id]: e.target.value }))} className="mt-2 min-h-11 w-full rounded-xl border border-village-border bg-village-base p-3 text-village-text">
                              {!themes.some(([value]) => value === child.avatarTheme) && <option value={child.avatarTheme ?? ""} disabled>Current legacy theme</option>}
                              {themes.map(([value, label]) => <option key={value} value={value}>{label}</option>)}
                            </select>
                          </label>
                          <button type="button" disabled={themeSaving !== null || !themeSelections[child.id] || themeSelections[child.id] === child.avatarTheme} onClick={() => void changeTheme(child.id, themeSelections[child.id])} className="min-h-11 w-full rounded-lg border border-village-focus px-3 text-sm disabled:opacity-50">{themeSaving === child.id ? "Saving…" : "Save theme"}</button>
                          <output aria-live="polite" className="block text-sm text-village-text">{themeMessages[child.id]}</output>
                        </div>}
                        <label className="text-sm text-village-text">Kids Mode layout
                          <select aria-label={`Kids Mode layout for ${child.name}`} value={modeOverrides[child.id] ?? child.kioskMode ?? "AUTO"} disabled={modeSaving === child.id} onChange={(e) => void saveKioskMode(child.id, e.target.value)} className="mt-2 w-full rounded-xl border border-village-border bg-village-base p-3 text-village-text">
                            <option value="AUTO">Automatic (based on age)</option>
                            <option value="JUNIOR">Junior — big buttons</option>
                            <option value="EXPLORER">Explorer — progress and rewards</option>
                            <option value="TEEN">Teen — compact dashboard</option>
                          </select>
                        </label>
                      <button type="button" onClick={() => { setAdjustChildId(child.id); setAdjustAmount("1"); setAdjustReason(""); setAdjusting(true); }}
                        className="min-h-11 rounded-lg border border-village-border px-3 text-sm">
                        Adjust stars
                      </button>
                      </div>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          )}

          {/* 10. BALANCE ADJUSTMENT */}
          {activeMenu === "user_children" && adjusting && selectedChild && (
            <div className="max-w-xl bg-village-card backdrop-blur-xl border border-village-border p-8 rounded-3xl space-y-6 shadow-2xl">
              <div>
                <h3 className="font-black text-xl text-village-text">Adjust stars for {selectedChild?.name}</h3>
                <p className="text-xs text-village-muted mt-1">Directly grant or deduct stars with an audit trail</p>
              </div>

              <form onSubmit={handleAdjustStars} className="space-y-4 text-xs">
                <div>
                  <label htmlFor="a11y-parent-page-tsx-20" className="block text-village-muted font-bold mb-1">
                    Stars to add or remove
                  </label>
                  <input id="a11y-parent-page-tsx-20"
                    type="text"
                    inputMode="numeric"
                    value={adjustAmount}
                    onChange={(e) => {
                      const val = e.target.value;
                      // Allow only numbers, an optional leading '-' or '+'
                      if (/^-?\d*$/.test(val) || /^\+?\d*$/.test(val)) {
                        setAdjustAmount(val);
                      }
                    }}
                    required
                    placeholder="-2 or 5"
                    className="w-full bg-village-base border border-village-border p-3.5 rounded-2xl text-village-text font-bold"
                  />
                </div>

                <div>
                  <label htmlFor="a11y-parent-page-tsx-21" className="block text-village-muted font-bold mb-1">Audit Reason (Required)</label>
                  <input id="a11y-parent-page-tsx-21"
                    type="text"
                    value={adjustReason}
                    onChange={(e) => setAdjustReason(e.target.value)}
                    required
                    placeholder="e.g. Bonus for helping grandma, or star correction"
                    className="w-full bg-village-base border border-village-border p-3.5 rounded-2xl text-village-text"
                  />
                </div>

                {selectedChild && (
                  <dl className="grid grid-cols-2 gap-4 rounded-lg border border-village-border bg-village-base p-4 text-sm">
                    <div><dt className="text-village-muted">Current balance</dt><dd className="mt-1 font-semibold">{selectedChild.stars} stars</dd></div>
                    <div><dt className="text-village-muted">After adjustment</dt><dd className="mt-1 font-semibold">{Number.isSafeInteger(adjustment) ? Math.max(0, selectedChild.stars + adjustment) : "—"} stars</dd></div>
                  </dl>
                )}
                <button
                  type="submit"
                  disabled={!selectedChild || !Number.isSafeInteger(adjustment) || adjustment === 0 || !adjustReason.trim()}
                  className="w-full py-4 disabled:opacity-50 bg-village-primary hover:bg-village-primary-hover font-black rounded-2xl text-village-on-primary shadow-lg shadow-amber-500/20 transition min-h-[48px]"
                >
                  Apply Star Adjustment
                </button>
                <button type="button" onClick={() => setAdjusting(false)} className="min-h-11 rounded-lg border border-village-border px-4">Close</button>
              </form>
            </div>
          )}

          
  </>;
}
