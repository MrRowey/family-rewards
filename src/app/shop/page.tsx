"use client";

import { useKioskSettings } from "@/hooks/useKioskSettings";
import React, { useState, useEffect, useCallback, useRef } from "react";
import Link from "next/link";
import Image from "next/image";
import { ArrowLeft, Lock, ShoppingBag, Sparkles, Clock, Star, Package } from "lucide-react";
import confetti from "canvas-confetti";
import { Child, Reward, RewardAssignment, PendingApproval } from "@/types";
import { sounds } from "@/lib/sound";
import { resolveKioskMode } from "@/lib/kiosk-age-mode";

const getRewardImage = (reward: Reward) => {
  const raw = reward as unknown as Record<string, unknown>;
  return (raw.imageUrl as string | undefined) || (raw.imageURL as string | undefined) || null;
};

const getRewardDesc = (reward: Reward) => {
  const raw = reward as unknown as Record<string, unknown>;
  return (raw.description as string | undefined) || null;
};

export default function RewardShop() {
  const { config: kioskConfig } = useKioskSettings(true);
  const [rewards, setRewards] = useState<Reward[]>([]);
  const [children, setChildren] = useState<Child[]>([]);
  const [selectedChildId, setSelectedChildId] = useState<string>("");
  const [pendingRedemptions, setPendingRedemptions] = useState<PendingApproval[]>([]);
  const [submittingId, setSubmittingId] = useState<string | null>(null);

  const [shopError, setShopError] = useState(false);
  const requestVersion = useRef(0);
  const [rewardChildId, setRewardChildId] = useState<string | null>(null);

  const loadShopData = useCallback(async () => {
    const version = ++requestVersion.current;
    try {
      if (selectedChildId) {
        const session = await fetch("/api/kiosk/select-child", {
          method: "POST", headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ childId: selectedChildId }),
        });
        if (!session.ok) throw new Error("Could not select shopper");
        if (version !== requestVersion.current) return;
      }
      const [rwRes, chRes, appRes] = await Promise.all([
        fetch(selectedChildId ? `/api/rewards?childId=${encodeURIComponent(selectedChildId)}` : "/api/rewards", { cache: "no-store" }),
        fetch("/api/children"),
        selectedChildId ? fetch(`/api/kiosk/pending-rewards?childId=${encodeURIComponent(selectedChildId)}`) : Promise.resolve(new Response("[]")),
      ]);

      const [nextRewards, chData, appData] = await Promise.all([
        rwRes.ok ? rwRes.json() : null, chRes.ok ? chRes.json() as Promise<Child[]> : null, appRes.ok ? appRes.json() : null,
      ]);
      if (version !== requestVersion.current) return;
      setShopError(!rwRes.ok || !chRes.ok || !appRes.ok);
      if (nextRewards) {
        setRewards(nextRewards);
        setRewardChildId(selectedChildId);
      }

      if (chData) {
        setChildren(chData);
        const requestedChild = new URLSearchParams(window.location.search).get("childId");
        setSelectedChildId((prev) => chData.some((child) => child.id === prev) ? prev
          : chData.find((child) => child.id === requestedChild)?.id ?? chData[0]?.id ?? "");
      }

      if (appData) {
        setPendingRedemptions(appData || []);
      }
    } catch (err) {
      if (version === requestVersion.current) setShopError(true);
      console.error("Failed to load shop data:", err);
    }
  }, [selectedChildId]);

  useEffect(() => {
    const refresh = () => { if (!document.hidden) void loadShopData(); };
    refresh();
    const timer = window.setInterval(refresh, 10000);
    window.addEventListener("focus", refresh);
    document.addEventListener("visibilitychange", refresh);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener("focus", refresh);
      document.removeEventListener("visibilitychange", refresh);
    };
  }, [loadShopData]);

  const activeChild = children.find((c) => c.id === selectedChildId);
  const activeChildAge = activeChild?.ageYears ?? 0;
  const juniorMode = activeChild ? resolveKioskMode(activeChild.ageYears, activeChild.kioskMode) === "JUNIOR" : false;

  const visibleRewards = (rewardChildId === selectedChildId && activeChild ? rewards : []).filter((reward) => {
    if (reward.isGroup || reward.currentStock <= 0) return false;
    if (reward.targetMonth != null && reward.targetMonth !== new Date().getMonth() + 1) return false;
    if (activeChildAge < reward.minAge || activeChildAge > reward.maxAge) return false;
    if (reward.assignments && reward.assignments.length > 0) {
      return reward.assignments.some((a: RewardAssignment) => a.childId === selectedChildId);
    }
    return true;
  });

  const childStars = activeChild?.stars || 0;
  const affordableRewards = visibleRewards.filter((r) => childStars >= r.starCost);
  const lockedRewards = visibleRewards.filter((r) => childStars < r.starCost).toSorted((a, b) => a.starCost - b.starCost);

  const handleClaimReward = async (e: React.MouseEvent, rewardId: string) => {
    e.preventDefault();
    e.stopPropagation();
    if (!selectedChildId || submittingId || shopError || rewardChildId !== selectedChildId) return;

    setSubmittingId(rewardId);

    try {
      const res = await fetch("/api/redemptions", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ childId: selectedChildId, rewardId }),
      });

      const data = await res.json();

      if (res.ok) {
        if (kioskConfig.soundEffects) sounds.playFanfare();
        if (!kioskConfig.reducedMotion) confetti({
          disableForReducedMotion: true,
          disableForReducedMotion: true,
          particleCount: 90,
          spread: 80,
          origin: { y: 0.6 },
        });
        await loadShopData();
      } else {
        if (kioskConfig.soundEffects) sounds.playLockedBuzz();
        alert(data.error || "Could not claim reward.");
      }
    } catch (err) {
      console.error("Claim error:", err);
      if (kioskConfig.soundEffects) sounds.playLockedBuzz();
      alert("Network error processing claim.");
    } finally {
      setSubmittingId(null);
    }
  };


  return (
    <main data-large-kiosk-text={kioskConfig.largeKioskText} data-reduced-motion={kioskConfig.reducedMotion} className="village-kiosk min-h-screen relative overflow-hidden bg-village-base text-village-text p-4 pb-28 sm:p-8 sm:pb-28 landscape:lg:pb-8 select-none touch-manipulation flex flex-col landscape:lg:flex-row gap-4 sm:gap-6">
      {/* Ambient background glows */}
      <div className="pointer-events-none absolute -top-40 right-1/4 w-[600px] h-[350px] bg-village-star/10 blur-[150px] rounded-full" />
      <div className="pointer-events-none absolute -bottom-40 left-10 w-[500px] h-[300px] bg-village-primary/10 blur-[140px] rounded-full" />

      {/* Left-Hand Sidebar: Child Card & Profile Switcher */}
      <aside className="relative z-10 w-full landscape:lg:w-80 shrink-0 flex flex-col justify-between bg-village-card backdrop-blur-xl border border-village-focus rounded-3xl p-4 landscape:lg:p-6 shadow-2xl">
        <div className="grid grid-cols-[auto_minmax(0,1fr)] items-center gap-x-3 text-left landscape:lg:flex landscape:lg:flex-col landscape:lg:text-center">
          {/* Top back button & shop title */}
          <div className="col-span-full w-full flex items-center justify-between mb-3 pb-3 landscape:lg:mb-8 border-b border-village-focus">
            <Link
              href="/"
              className="p-3 bg-village-hover hover:bg-village-hover border border-village-border rounded-2xl transition active:scale-95 min-h-[48px] min-w-[48px] flex items-center justify-center shadow-md"
              aria-label="Back to home"
            >
              <ArrowLeft className="w-6 h-6 text-village-text" />
            </Link>
            <span className="text-xs uppercase font-extrabold tracking-widest text-village-primary flex items-center gap-1.5">
              <ShoppingBag className="w-4 h-4" /> Kiosk Store
            </span>
          </div>

          {/* Child Big Avatar */}
          <div className="relative row-span-2 landscape:lg:mb-5">
            {activeChild?.avatar && activeChild.avatar.startsWith("/") ? (
              <div className="w-14 h-14 landscape:lg:w-32 landscape:lg:h-32 rounded-2xl landscape:lg:rounded-3xl overflow-hidden ring-4 ring-village-focus shadow-2xl shadow-black/10">
                <Image
                  src={activeChild.avatar}
                  alt={activeChild.name}
                  width={128}
                  height={128}
                  unoptimized
                  className="w-full h-full object-cover"
                />
              </div>
            ) : (
              <div className="w-14 h-14 landscape:lg:w-32 landscape:lg:h-32 rounded-2xl landscape:lg:rounded-3xl bg-village-hover border border-village-focus flex items-center justify-center text-3xl landscape:lg:text-7xl shadow-2xl shadow-black/10">
                {activeChild?.avatar || "👤"}
              </div>
            )}
          </div>

          {/* Child Name */}
          <h2 className="wrap-break-word text-xl landscape:lg:text-3xl font-black text-village-text tracking-tight landscape:lg:mb-3">
            {activeChild?.name || "Shopper"}
          </h2>

          {/* Big Star Balance Badge */}
          <div className="w-full bg-village-card border border-village-star p-2 rounded-2xl shadow-inner flex flex-wrap items-center gap-2 landscape:lg:flex-col landscape:lg:p-4 landscape:lg:mb-6">
            <span className="text-xs uppercase tracking-wider font-extrabold text-village-star mb-1">
              Your Star Balance
            </span>
            <div className="flex items-center gap-2.5">
              <Star className="w-7 h-7 text-village-star fill-village-star animate-pulse" />
              <span className="text-2xl landscape:lg:text-4xl font-black text-village-star">{childStars}</span>
            </div>
          </div>
        </div>

        {/* Quick Sibling Switcher */}
        <div className="mt-3 pt-3 border-t border-village-focus">
          <p className="text-[11px] uppercase tracking-wider font-extrabold text-village-muted mb-2.5 text-center">
            Switch Shopper
          </p>
          <div className="grid grid-cols-2 gap-2">
            {children.map((c) => {
              const isActive = selectedChildId === c.id;
              return (
                <button
                  key={c.id}
                  type="button"
                  disabled={submittingId !== null || rewardChildId !== selectedChildId || isActive}
                  onClick={() => {
                    if (kioskConfig.soundEffects) sounds.playPop();
                    setRewardChildId(null);
                    setPendingRedemptions([]);
                    setSelectedChildId(c.id)
                  }}
                  className={`p-2.5 rounded-xl font-bold text-xs transition flex items-center justify-center gap-2 min-h-[48px] active:scale-95 ${
                    isActive
                      ? "bg-village-primary text-village-on-primary shadow-lg shadow-black/10 border border-village-focus"
                      : "bg-village-hover text-village-text hover:bg-village-hover border border-transparent"
                  }`}
                >
                  <span className="text-base">{c.avatar}</span>
                  <span className="truncate">{c.name}</span>
                </button>
              );
            })}
          </div>
        </div>
      </aside>

      {/* Right Area: Storefront Shelves */}
      <section className="relative z-10 flex-1 min-w-0 overflow-y-auto space-y-8 pr-1">
        {shopError && <p role="alert" className="rounded-lg border border-village-danger p-3 text-sm text-village-danger">Could not refresh the shop. Trying again automatically.</p>}
        {rewardChildId !== selectedChildId || (shopError && visibleRewards.length === 0) ? (
          !shopError && <output className="block text-sm text-village-text">Loading shop…</output>
        ) : visibleRewards.length === 0 ? (
          <div className="bg-village-card backdrop-blur-xl border border-village-focus rounded-3xl p-6 sm:p-10 text-center max-w-xl mx-auto shadow-2xl mt-12">
            <div className="w-20 h-20 bg-village-card border border-village-star rounded-3xl flex items-center justify-center mx-auto mb-5 text-4xl">
              🎁
            </div>
            <h2 className="text-2xl font-black text-village-text">The Store is Empty</h2>
            <p className="text-village-muted text-sm mt-2 leading-relaxed">
              No rewards are currently in stock for {activeChild?.name || "this profile"}. Check back soon or visit Parent Mode to restock!
            </p>
          </div>
        ) : (
          <>
            {/* Shelf 1: Available Now (Can Afford) */}
            <div>
              <div className="flex flex-wrap items-center justify-between gap-2 mb-4">
                <h3 className="text-2xl font-black tracking-tight flex items-center gap-2.5 text-village-text">
                  <Sparkles className="w-6 h-6 text-village-star" /> Ready to Redeem
                </h3>
                <span className="text-xs font-extrabold bg-village-card border border-village-success text-village-success px-3 py-1 rounded-full">
                  {affordableRewards.length} Available
                </span>
              </div>

              {affordableRewards.length === 0 ? (
                <div className="bg-village-card border border-dashed border-village-border rounded-3xl p-8 text-center text-sm text-village-muted">
                  Keep earning stars to unlock items on the shelves below! ⭐
                </div>
              ) : (
                <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-3 gap-5">
                  {affordableRewards.map((reward) => {
                    const img = getRewardImage(reward);
                    const desc = getRewardDesc(reward);
                    const isPending = pendingRedemptions.some(
                      (pr) => pr.child?.id === selectedChildId && pr.reward?.id === reward.id
                    );
                    const isSubmitting = submittingId === reward.id;

                    return (
                      <div
                        key={reward.id}
                        className={`rounded-3xl p-5 shadow-2xl backdrop-blur-xl flex flex-col justify-between transition-all duration-300 border ${
                          isPending
                            ? "bg-village-card border-village-star"
                            : "bg-village-card border-village-focus hover:border-village-star hover:-translate-y-1"
                        }`}
                      >
                        <div>
                          <div className="flex items-start justify-between gap-3 mb-3">
                            <div className="relative">
                              {img ? (
                                <div className="w-16 h-16 rounded-2xl overflow-hidden ring-2 ring-village-border shadow-lg">
                                  <Image
                                    src={img}
                                    alt={reward.title}
                                    width={64}
                                    height={64}
                                    unoptimized
                                    className="w-full h-full object-cover"
                                  />
                                </div>
                              ) : (
                                <span className="text-5xl filter drop-shadow-md">{reward.icon}</span>
                              )}
                            </div>

                            <div className="inline-flex items-center gap-1.5 bg-village-card border border-village-star text-village-star px-3 py-1 rounded-full font-black text-sm shadow-inner">
                              <Star className="w-3.5 h-3.5 fill-village-star text-village-star" />
                              {reward.starCost}
                            </div>
                          </div>

                          <h4 className="text-xl font-black text-village-text tracking-tight mb-1">
                            {reward.title}
                          </h4>

                          {desc && (
                            <p className="text-xs text-village-muted mb-3 line-clamp-2 leading-relaxed">
                              {desc}
                            </p>
                          )}

                          <div className="flex items-center gap-1.5 text-[11px] text-village-muted mb-4 font-semibold">
                            <Package className="w-3 h-3 text-village-muted" />
                            <span>
                              Stock: <strong className="text-village-text">{reward.currentStock} left</strong>
                            </span>
                          </div>
                        </div>

                        <div className="pt-3 border-t border-village-focus">
                          {isPending ? (
                            <div className="w-full min-h-[46px] bg-village-card text-village-star border border-village-star px-3 py-2.5 rounded-2xl font-black text-xs flex items-center justify-center gap-2">
                              <Clock className="w-4 h-4 text-village-star animate-pulse" /> Pending Approval
                            </div>
                          ) : (
                            <button
                              type="button"
                              disabled={submittingId !== null || shopError}
                              onClick={(e) => handleClaimReward(e, reward.id)}
                              className="w-full min-h-[48px] bg-village-primary hover:bg-village-primary-hover text-village-on-primary font-black py-3 rounded-2xl flex items-center justify-center gap-2 shadow-xl shadow-black/10 active:scale-[0.98] transition cursor-pointer text-sm"
                            >
                              <Sparkles className="w-4 h-4 fill-village-on-primary text-village-on-primary" />
                              {isSubmitting ? "Submitting..." : "Redeem Prize"}
                            </button>
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </div>

            {/* Shelf 2: Goal Vault (Locked / Need More Stars) */}
            {lockedRewards.length > 0 && (
              <div className="pt-4">
                <div className="flex flex-wrap items-center justify-between gap-2 mb-4">
                  <h3 className="text-xl font-black tracking-tight flex items-center gap-2 text-village-text">
                    <Lock className="w-5 h-5 text-village-muted" /> Goal Vault (Need More Stars)
                  </h3>
                  <span className="text-xs font-extrabold bg-village-hover text-village-muted px-3 py-1 rounded-full border border-village-border">
                    {lockedRewards.length} Locked
                  </span>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-3 gap-5">
                  {lockedRewards.map((reward) => {
                    const img = getRewardImage(reward);
                    const desc = getRewardDesc(reward);
                    const deficit = reward.starCost - childStars;
                    const progress = Math.min(100, Math.round((childStars / reward.starCost) * 100));

                    return (
                      <div
                        key={reward.id}
                        className="relative rounded-3xl p-5 bg-village-card border border-village-border shadow-lg backdrop-blur-md flex flex-col justify-between transition-colors"
                      >
                        <button
                          type="button"
                          aria-label={`Locked reward: ${reward.title}`}
                          onClick={() => { if (kioskConfig.soundEffects) sounds.playLockedBuzz(); }}
                          className="absolute inset-0 z-10 rounded-3xl cursor-not-allowed focus-visible:outline-2 focus-visible:outline-village-focus"
                        />
                        <div>
                          <div className="flex items-start justify-between gap-3 mb-3">
                            <div className="relative grayscale opacity-80">
                              {img ? (
                                <div className="w-16 h-16 rounded-2xl overflow-hidden ring-2 ring-village-border">
                                  <Image
                                    src={img}
                                    alt={reward.title}
                                    width={64}
                                    height={64}
                                    unoptimized
                                    className="w-full h-full object-cover"
                                  />
                                </div>
                              ) : (
                                <span className="text-5xl">{reward.icon}</span>
                              )}
                            </div>

                            <div className="inline-flex items-center gap-1.5 bg-village-hover border border-village-border text-village-text px-3 py-1 rounded-full font-black text-sm">
                              <Star className="w-3.5 h-3.5 text-village-muted" />
                              {reward.starCost}
                            </div>
                          </div>

                          <h4 className="text-xl font-black text-village-text tracking-tight mb-1 flex items-center gap-2">
                            <Lock className="w-4 h-4 text-village-muted shrink-0" />
                            <span className="truncate">{reward.title}</span>
                          </h4>

                          {desc && (
                            <p className="text-xs text-village-muted mb-3 line-clamp-2 leading-relaxed">
                              {desc}
                            </p>
                          )}
                        </div>

                        {/* Progress Bar & Star Deficit */}
                        <div className="pt-3 border-t border-village-focus space-y-2">
                          <div className="flex items-center justify-between text-xs font-bold text-village-muted">
                            <span>Savings Progress</span>
                            <span className="text-village-star font-black">
                              Need {deficit} more ⭐
                            </span>
                          </div>
                          <div className="w-full bg-village-base h-3 rounded-full overflow-hidden border border-village-focus p-0.5">
                            <div
                              className="bg-village-star h-full rounded-full transition-all duration-500"
                              style={{ width: `${progress}%` }}
                            />
                          </div>
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            )}
          </>
        )}
      </section>
      {activeChild && (
        <nav aria-label="Kiosk navigation" className="fixed inset-x-0 bottom-0 z-30 flex items-center justify-around gap-3 border-t border-village-border bg-village-base px-4 pt-2 pb-[max(0.5rem,env(safe-area-inset-bottom))] landscape:lg:hidden">
          <Link href={"/kid/" + encodeURIComponent(activeChild.id)} className={`flex items-center rounded-xl px-3 font-bold ${juniorMode ? "min-h-16 bg-village-primary text-lg text-village-on-primary" : "min-h-12"}`}>{juniorMode ? "🏠 My Chores" : "Chores"}</Link>
          <span className="whitespace-nowrap text-village-star" aria-label={childStars + " stars"}>★ {childStars}</span>
          <span aria-current="page" className="flex min-h-12 items-center gap-2 font-bold text-village-primary"><ShoppingBag size={20} /> Shop</span>
        </nav>
      )}
    </main>
  );
}