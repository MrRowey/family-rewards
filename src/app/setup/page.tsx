"use client";

import { useRef, useState } from "react";
import { resolveKioskMode } from "@/lib/kiosk-age-mode";
import { calculateAgeProfile } from "@/lib/ageRules";
import Image from "next/image";
import Link from "next/link";
import { DEFAULT_TASK_VAULT, type DefaultTask } from "@/lib/presentTasks";
import { onboardingSchema } from "@/lib/validation/onboarding";

const headings = ["Welcome", "Parent security", "Your little heroes", "Starter chores", "Starter rewards", "Ready to go"];
const field = "w-full rounded-xl border border-village-border bg-village-hover px-3 py-2";
const button = "rounded-xl border border-village-border px-4 py-2 font-semibold";
const primary = "rounded-xl bg-village-primary text-village-on-primary px-5 py-3 font-bold disabled:opacity-50";

function LayoutPreview({ dob, today }: { dob: string; today: Date }) {
  if (!dob || !Number.isFinite(Date.parse(dob)) || dob > today.toISOString().slice(0, 10)) return null;
  const age = calculateAgeProfile(new Date(dob + "T12:00:00"), today).ageYears;
  const mode = resolveKioskMode(age);
  const details = {
    JUNIOR: ["Junior", "Large touch targets and simple visual choices"],
    EXPLORER: ["Explorer", "More independence with clear task and reward cards"],
    TEEN: ["Teen", "Compact layout with more information at a glance"],
  }[mode];
  return <aside className="rounded-xl border border-village-border p-3 space-y-2">
    <p className="font-semibold">{details[0]} layout · age {age}</p>
    <p className="text-sm">{details[1]}</p>
    <div aria-hidden="true" className={mode === "JUNIOR" ? "grid grid-cols-2 gap-2" : mode === "EXPLORER" ? "grid grid-cols-3 gap-2" : "grid grid-cols-1 gap-1"}>
      {["Chores", "Rewards", "Profile"].slice(0, mode === "JUNIOR" ? 2 : 3).map((label, i) => <div key={label} className={"rounded-lg border border-village-border bg-village-hover text-center " + (mode === "JUNIOR" ? "py-5 text-lg" : mode === "EXPLORER" ? "py-3 text-sm" : "py-1 text-xs")}>{["✓", "★", "●"][i]} {label}</div>)}
    </div>
    <p className="text-xs text-village-muted">Illustrative preview. Parents can change the layout later.</p>
  </aside>;
}

export default function FirstTimeSetup() {
  const [step, setStep] = useState(0);
  const [today] = useState(() => new Date());
  const headingRef = useRef<HTMLHeadingElement>(null);
  function goToStep(next: number) {
    setStep(next);
    setError("");
    headingRef.current?.focus();
  }
  const [acknowledged, setAcknowledged] = useState(false);
  const [pin, setPin] = useState("");
  const [confirm, setConfirm] = useState("");
  const [children, setChildren] = useState([{ name: "", dob: "" }]);
  const [chores, setChores] = useState<DefaultTask[]>([]);
  const [rewards, setRewards] = useState(["Choose a family film", "Extra story time", "Choose dinner", "Family game night", "Extra play time"].map((title, i) => ({ title, starCost: 5 + i * 5, monthlyStock: 1 })));
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [configured, setConfigured] = useState(false);
  const payload = { acknowledged, pin, children, chores, rewards };
  const validation = onboardingSchema.safeParse(payload);
  const valid = step === 0 ? acknowledged : step === 1 ? /^\d{4,8}$/.test(pin) && pin === confirm : step === 2 ? children.every(c => c.name.trim() && c.dob && c.dob <= today.toISOString().slice(0, 10)) : step === 3 ? chores.length > 0 && chores.every(c => c.title.trim() && Number.isInteger(c.starValue) && c.starValue >= 1 && c.starValue <= 100000) : step === 4 ? rewards.every(r => r.title.trim() && Number.isInteger(r.starCost) && r.starCost >= 1 && r.starCost <= 1000000 && Number.isInteger(r.monthlyStock) && r.monthlyStock >= 1 && r.monthlyStock <= 1000000) : validation.success;

  async function finish() {
    if (busy || !validation.success) return;
    setBusy(true);
    setError("");
    try {
      const response = await fetch("/api/setup", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(validation.data) });
      if (response.ok) { window.location.replace("/parent?onboarding=1"); return; }
      if (response.status === 403 || response.status === 409) setConfigured(true);
      const result = await response.json().catch(() => ({}));
      setError(result.error || "Setup failed. Please try again.");
    } catch {
      setError("Connection interrupted. Retry or return to the Family Hub if setup already completed.");
    } finally { setBusy(false); }
  }

  return <main className="min-h-screen bg-village-base text-village-text p-4 sm:p-8 flex justify-center items-center">
    <section className="w-full max-w-2xl bg-village-card border border-village-border rounded-3xl p-5 sm:p-8 space-y-6 shadow-xl">
      <header className="flex items-center gap-3"><Image src="/branding/logo.svg" alt="" width={48} height={40}/><div><h1 className="text-2xl font-black">Little Heroes Village</h1><p className="text-village-muted">Step {step + 1} of 6</p></div></header>
      <progress className="w-full accent-village-primary" value={step + 1} max={6} aria-label="Setup progress"/>
      <h2 ref={headingRef} tabIndex={-1} className="text-xl font-bold">{headings[step]}</h2>
      {error && <p role="alert" className="text-village-danger">{error}</p>}
      {configured && <Link className="underline" href="/">Return to the Family Hub and sign in</Link>}
      <form className="space-y-4" onSubmit={e => { e.preventDefault(); if (!valid || busy) return; setError(""); if (step === 5) void finish(); else goToStep(step + 1); }}>
        <fieldset disabled={busy} className="space-y-4 min-w-0">
        {step === 0 && <><p>Build healthy routines, celebrate achievements and make everyday chores rewarding together.</p><p>Little Heroes Village is a free, independent hobby project originally built for the author's own family. Future updates, fixes and support are discretionary and are not guaranteed.</p><label className="flex gap-3 items-start"><input type="checkbox" checked={acknowledged} onChange={e => setAcknowledged(e.target.checked)}/>I understand and wish to continue.</label></>}
        {step === 1 && <><p>Choose a PIN of four to eight digits to protect parent settings.</p><label className="block">Parent PIN<input className={field} type="password" autoComplete="new-password" inputMode="numeric" maxLength={8} value={pin} onChange={e => setPin(e.target.value.replace(/\D/g, ""))}/></label><label className="block">Confirm PIN<input className={field} type="password" autoComplete="new-password" inputMode="numeric" maxLength={8} value={confirm} onChange={e => setConfirm(e.target.value.replace(/\D/g, ""))}/></label>{confirm && pin !== confirm && <output>PINs do not match.</output>}</>}
        {step === 2 && <><p>Layouts are chosen automatically by age. Children can customise their avatars after setup.</p>{children.map((child, i) => <div key={i} className="border border-village-border rounded-xl p-3 space-y-2"><label className="block">Child {i + 1} name<input className={field} required maxLength={50} value={child.name} onChange={e => setChildren(old => old.map((c,j) => j === i ? {...c,name:e.target.value}:c))}/></label><label className="block">Date of birth<input className={field} required type="date" max={today.toISOString().slice(0,10)} value={child.dob} onChange={e => setChildren(old => old.map((c,j) => j === i ? {...c,dob:e.target.value}:c))}/></label><button type="button" className={button} disabled={children.length === 1} onClick={() => setChildren(old => old.filter((_,j) => j !== i))}>Remove child {i+1}</button><LayoutPreview dob={child.dob} today={today}/></div>)}<button type="button" className={button} disabled={children.length >= 20} onClick={() => setChildren(old => [...old,{name:"",dob:""}])}>Add child</button></>}
        {step === 3 && <><p>Choose presets or add your own. Assign them to children later in the scheduler.</p><div className="flex flex-wrap gap-2">{DEFAULT_TASK_VAULT.map(task => <button key={task.title} type="button" className={button} disabled={chores.length >= 50 || chores.some(c => c.title === task.title)} onClick={() => setChores(old => [...old,{...task}])}>{task.icon} {task.title} (ages {task.minAge}–{task.maxAge})</button>)}</div>{chores.map((chore,i) => <div key={i} className="border border-village-border rounded-xl p-3 space-y-2"><label className="block">Chore title<input className={field} required maxLength={100} value={chore.title} onChange={e => setChores(old => old.map((c,j) => j === i ? {...c,title:e.target.value}:c))}/></label><label className="block">Stars<input className={field} type="number" required min={1} max={100000} value={chore.starValue} onChange={e => setChores(old => old.map((c,j) => j === i ? {...c,starValue:Number(e.target.value)}:c))}/></label><button type="button" className={button} onClick={() => setChores(old => old.filter((_,j) => j !== i))}>Remove chore {i+1}</button></div>)}<button type="button" className={button} disabled={chores.length >= 50} onClick={() => setChores(old => [...old,{title:"",icon:"⭐",starValue:1,minAge:0,maxAge:18,subSteps:[]}])}>Add custom chore</button></>}
        {step === 4 && <><p>Personalise four or five starter rewards. Allocate them in the Shop Planner after setup.</p>{rewards.map((reward,i) => <div key={i} className="border border-village-border rounded-xl p-3 space-y-2"><label className="block">Reward {i+1}<input className={field} required maxLength={100} value={reward.title} onChange={e => setRewards(old => old.map((r,j) => j === i ? {...r,title:e.target.value}:r))}/></label><label className="block">Star cost<input className={field} type="number" required min={1} max={1000000} value={reward.starCost} onChange={e => setRewards(old => old.map((r,j) => j === i ? {...r,starCost:Number(e.target.value)}:r))}/></label><label className="block">Monthly stock<input className={field} type="number" required min={1} max={1000000} value={reward.monthlyStock} onChange={e => setRewards(old => old.map((r,j) => j === i ? {...r,monthlyStock:Number(e.target.value)}:r))}/></label><button type="button" className={button} disabled={rewards.length <= 4} onClick={() => setRewards(old => old.filter((_,j) => j !== i))}>Remove reward {i+1}</button></div>)}{rewards.length < 5 && <button type="button" className={button} onClick={() => setRewards(old => [...old,{title:"",starCost:5,monthlyStock:1}])}>Add reward</button>}</>}
        {step === 5 && <><p>Ready to create {children.length} child profile(s), {chores.length} chores and {rewards.length} rewards.</p><p>Next, schedule chores and allocate rewards in your parent dashboard. Nothing is assigned automatically.</p>{!validation.success && <p role="alert">Some entries are invalid. Go back and review your details.</p>}</>}
        </fieldset>
        <div className="flex justify-between gap-3"><button type="button" className={button} disabled={step === 0 || busy} onClick={() => goToStep(step-1)}>Back</button><button className={primary} disabled={!valid || busy || configured} type="submit">{busy ? "Creating your village…" : step === 5 ? "Create village" : "Continue"}</button></div>
      </form>
    </section>
  </main>;
}
