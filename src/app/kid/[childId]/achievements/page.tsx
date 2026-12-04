"use client";

import { use, useEffect, useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { ArrowLeft, Lock } from "lucide-react";
import { CompactXpProgress, type ProgressionRules } from "@/components/kiosk/CompactXpProgress";
import { avatarCurrencyName } from "@/lib/avatar-currency-names";
import { useKioskSettings } from "@/hooks/useKioskSettings";

type Rule = "TOTAL_TASKS" | "STARS_EARNED" | "REWARDS_REDEEMED" | "STREAK_DAYS";
type Achievement = { key: string; title: string; icon: string; description: string; ruleType: Rule; threshold: number; current: number; unlocked: boolean };
type Data = { progress: { level: number; current: number; required: number; percent: number }; avatarCoins: number; avatarTheme: string | null; rules: ProgressionRules; achievements: Achievement[] };
const tabs: { key: "ALL" | Rule; label: string; icon: string }[] = [
  { key: "ALL", label: "All", icon: "🏆" },
  { key: "TOTAL_TASKS", label: "Chores", icon: "🧹" },
  { key: "STARS_EARNED", label: "Stars", icon: "⭐" },
  { key: "REWARDS_REDEEMED", label: "Rewards", icon: "🎁" },
  { key: "STREAK_DAYS", label: "Streaks", icon: "🔥" },
];
const units: Record<Rule, string> = { TOTAL_TASKS: "chores", STARS_EARNED: "Stars", REWARDS_REDEEMED: "rewards", STREAK_DAYS: "days" };

export default function AchievementsPage({ params }: { params: Promise<{ childId: string }> }) {
  const { childId } = use(params);
  const router = useRouter();
  const { config } = useKioskSettings(true);
  const [data, setData] = useState<Data | null>(null);
  const [tab, setTab] = useState<"ALL" | Rule>("ALL");
  const [error, setError] = useState("");

  useEffect(() => {
    let active = true;
    fetch(`/api/children/${encodeURIComponent(childId)}/progress`, { cache: "no-store" })
      .then(async response => { if (!response.ok) throw new Error("Could not load achievements"); return response.json() as Promise<Data>; })
      .then(result => { if (active) setData(result); })
      .catch(() => { if (active) setError("Could not load achievements. Please try again."); });
    return () => { active = false; };
  }, [childId]);

  const visible = useMemo(() => (data?.achievements || []).filter(item => tab === "ALL" || item.ruleType === tab), [data, tab]);
  const unlocked = data?.achievements.filter(item => item.unlocked).length ?? 0;
  return <main data-reduced-motion={config.reducedMotion} data-large-kiosk-text={config.largeKioskText} className="village-kiosk min-h-screen bg-village-base px-4 py-6 text-village-text sm:px-8">
    <div className="mx-auto max-w-6xl space-y-6">
      <header className="flex flex-wrap items-center gap-4">
        <button type="button" onClick={() => router.push(`/kid/${encodeURIComponent(childId)}/profile`)} aria-label="Back to profile" className="flex h-14 w-14 items-center justify-center rounded-2xl bg-village-hover"><ArrowLeft/></button>
        <div className="flex-1"><h1 className="text-3xl font-black sm:text-4xl">🏆 My Achievements</h1><p className="text-village-text">Collect badges and earn themed rewards!</p></div>
        <div className="rounded-2xl border border-village-star bg-village-card px-5 py-3 font-black text-village-star">🪙 {data?.avatarCoins ?? "—"} {avatarCurrencyName(data?.avatarTheme, data?.avatarCoins ?? 0)}</div>
      </header>
      {error && <p role="alert" className="rounded-xl bg-village-card border border-village-danger text-village-danger p-4">{error}</p>}
      {!data && !error && <output>Loading your achievements…</output>}
      {data && <>
        <CompactXpProgress progress={data.progress} avatarCoins={data.avatarCoins} theme={data.avatarTheme} rules={data.rules} />
        <p className="text-sm text-village-text">{unlocked} of {data.achievements.length} achievements unlocked · +{data.rules.coinsPerAchievement} {avatarCurrencyName(data.avatarTheme, data.rules.coinsPerAchievement)} for each new badge</p>
        <nav aria-label="Achievement categories" className="flex gap-2 overflow-x-auto pb-2">
          {tabs.map(item => <button key={item.key} type="button" aria-pressed={tab === item.key} onClick={() => setTab(item.key)} className={`min-h-12 shrink-0 rounded-xl border px-4 font-bold ${tab === item.key ? "border-village-focus bg-village-primary text-village-on-primary" : "border-village-border bg-village-hover"}`}>{item.icon} {item.label}</button>)}
        </nav>
        <section aria-label="Achievement badges" className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
          {visible.map(item => <article key={item.key} className={`rounded-3xl border p-5 ${item.unlocked ? "border-village-star bg-village-card" : "border-village-border bg-village-card"}`}>
            <div className="mb-3 flex items-start justify-between"><span className={`text-5xl ${item.unlocked ? "" : "grayscale opacity-50"}`}>{item.icon}</span>{item.unlocked ? <span className="rounded-full bg-village-card border border-village-success px-3 py-1 text-xs font-bold text-village-success">Unlocked</span> : <Lock className="text-village-muted"/>}</div>
            <h2 className="text-lg font-black">{item.title}</h2><p className="mt-1 min-h-10 text-sm text-village-text">{item.description}</p>
            <div className="mt-4 flex justify-between text-sm"><span>{item.current} / {item.threshold} {units[item.ruleType]}</span><span className="font-bold text-village-star">+{data.rules.coinsPerAchievement} {avatarCurrencyName(data.avatarTheme, data.rules.coinsPerAchievement)}</span></div>
            <progress aria-label={`${item.title} progress`} max={item.threshold} value={Math.min(item.current, item.threshold)} className={`mt-2 block h-3 w-full overflow-hidden rounded-full bg-village-hover [&::-webkit-progress-bar]:bg-village-hover ${item.unlocked ? "accent-village-star [&::-webkit-progress-value]:bg-village-star [&::-moz-progress-bar]:bg-village-star" : "accent-village-primary [&::-webkit-progress-value]:bg-village-primary [&::-moz-progress-bar]:bg-village-primary"}`}/>
          </article>)}
        </section>
      </>}
    </div>
  </main>;
}
