"use client";

import { Check, X, RotateCcw } from "lucide-react";
import { useEffect, useState } from "react";
import type { NavigationMenu, TaskCompletionRecord, RewardRedemptionRecord } from "@/features/admin/types";

interface ApprovalSectionsProps {
  activeMenu: NavigationMenu;
  busy: boolean;
  message: string;
  pendingTasks: TaskCompletionRecord[];
  pendingRedemptions: RewardRedemptionRecord[];
  handleTaskApproval: (id: string, action: "APPROVE" | "DECLINE") => Promise<void>;
  handleShopApproval: (id: string, action: "APPROVE" | "DECLINE") => Promise<void>;
}

export function ApprovalSections({ activeMenu, busy, message, pendingTasks, pendingRedemptions, handleTaskApproval, handleShopApproval }: ApprovalSectionsProps) {
  if (activeMenu !== "task_approvals") return null;
  return <div className="grid min-w-0 items-start gap-6 xl:grid-cols-2">
          <div className="col-span-full grid grid-cols-2 gap-3">
            <div className="rounded-2xl border border-village-border bg-village-card p-4"><p className="text-sm text-village-muted">Chores awaiting review</p><p className="text-2xl font-black text-village-primary">{pendingTasks.length}</p></div>
            <div className="rounded-2xl border border-village-border bg-village-card p-4"><p className="text-sm text-village-muted">Rewards awaiting review</p><p className="text-2xl font-black text-village-star">{pendingRedemptions.length}</p></div>
          </div>
          <output aria-live="polite" className="col-span-full text-sm text-village-text empty:hidden">{message}</output>
{/* 1. TASK APPROVALS */}
          <section className="min-w-0 space-y-4">
            <h3 className="text-lg font-semibold">Completed Chores</h3>
            <div className="space-y-4">
              {pendingTasks.length === 0 ? (
                <div className="bg-village-card border border-village-border p-5 rounded-2xl text-center text-village-muted">
                  <div className="w-10 h-10 bg-village-card border border-village-success rounded-2xl flex items-center justify-center mx-auto mb-2 text-xl">
                    ✨
                  </div>
                  <h3 className="text-xl font-bold text-village-text">No pending chore reviews!</h3>
                  <p className="text-xs text-village-muted mt-1">All chore submissions have been approved or processed.</p>
                </div>
              ) : (
                <div className="grid grid-cols-1 gap-3">
                  {pendingTasks.map((comp) => (
                    <div key={comp.id} className="bg-village-card border border-village-border p-4 rounded-2xl flex min-w-0 flex-col gap-4">
                      <div className="flex min-w-0 items-center gap-3">
                        <span className="shrink-0 text-3xl">{comp.task?.icon}</span>
                        <div className="min-w-0">
                          <h3 className="break-words font-black text-lg text-village-text">{comp.task?.title}</h3>
                          <div className="flex flex-wrap items-center gap-2 mt-1">
                            <span className="text-xs text-village-muted">Child: <strong className="text-village-primary">{comp.child?.name}</strong></span>
                            <span className="text-village-muted">•</span>
                            <span className="text-village-star text-xs font-black">+{comp.task?.starValue} ⭐</span>
                          </div>
                        </div>
                      </div>
                      <div className="flex flex-wrap gap-2">
                        <button type="button" disabled={busy} onClick={() => handleTaskApproval(comp.id, "DECLINE")} className="flex min-h-11 flex-1 items-center justify-center gap-2 rounded-xl border border-village-danger px-3 py-2 text-sm font-bold text-village-danger disabled:opacity-50">
                          <X className="w-4 h-4 shrink-0" /> Decline
                        </button>
                        <button type="button" disabled={busy} onClick={() => handleTaskApproval(comp.id, "APPROVE")} className="flex min-h-11 flex-1 items-center justify-center gap-2 rounded-xl bg-village-primary px-3 py-2 text-sm font-bold text-village-on-primary hover:bg-village-primary-hover disabled:opacity-50">
                          <Check className="w-4 h-4 shrink-0" /> Approve
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </section>

          {/* 2. SHOP APPROVALS */}
          <section className="min-w-0 space-y-4">
            <h3 className="text-lg font-semibold">Shop Redemptions</h3>
            <div className="space-y-4">
              {pendingRedemptions.length === 0 ? (
                <div className="bg-village-card border border-village-border p-5 rounded-2xl text-center text-village-muted">
                  <div className="w-10 h-10 bg-village-card border border-village-star rounded-2xl flex items-center justify-center mx-auto mb-2 text-xl">
                    🎁
                  </div>
                  <h3 className="text-xl font-bold text-village-text">No pending shop redemptions!</h3>
                  <p className="text-xs text-village-muted mt-1">Children haven&apos;t claimed any new prizes requiring review.</p>
                </div>
              ) : (
                <div className="grid grid-cols-1 gap-3">
                  {pendingRedemptions.map((red) => (
                    <div key={red.id} className="bg-village-card border border-village-border p-4 rounded-2xl flex min-w-0 flex-col gap-4">
                      <div className="flex min-w-0 items-center gap-3">
                        <span className="shrink-0 text-3xl">{red.reward?.icon}</span>
                        <div className="min-w-0">
                          <h3 className="break-words font-black text-lg text-village-text">{red.reward?.title}</h3>
                          <div className="flex flex-wrap items-center gap-2 mt-1">
                            <span className="text-xs text-village-muted">Child: <strong className="text-village-primary">{red.child?.name}</strong></span>
                            <span className="text-village-muted">•</span>
                            <span className="text-village-star text-xs font-black">Cost: {red.reward?.starCost} ⭐</span>
                          </div>
                        </div>
                      </div>
                      <div className="flex flex-wrap gap-2">
                        <button type="button" disabled={busy} onClick={() => handleShopApproval(red.id, "DECLINE")} className="flex min-h-11 flex-1 items-center justify-center gap-2 rounded-xl border border-village-danger px-3 py-2 text-sm font-bold text-village-danger disabled:opacity-50">
                          <X className="w-4 h-4 shrink-0" /> Decline
                        </button>
                        <button type="button" disabled={busy} onClick={() => handleShopApproval(red.id, "APPROVE")} className="flex min-h-11 flex-1 items-center justify-center gap-2 rounded-xl bg-village-primary px-3 py-2 text-sm font-bold text-village-on-primary hover:bg-village-primary-hover disabled:opacity-50">
                          <Check className="w-4 h-4 shrink-0" /> Grant Reward
                        </button>
                      </div>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </section>

          <RecentApprovedChores />
  </div>;
}

type ReversibleChore = { id: string; taskName: string; childName: string; starsAwarded: number | null; canReverse: boolean };

function RecentApprovedChores() {
  const [chores, setChores] = useState<ReversibleChore[]>([]);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [message, setMessage] = useState("");
  const load = async () => {
    const response = await fetch("/api/parent/completions/recent", { cache: "no-store" });
    if (!response.ok) throw new Error("Unable to load approved chores");
    setChores(await response.json());
  };
  useEffect(() => {
    let mounted = true;
    void fetch("/api/parent/completions/recent", { cache: "no-store" })
      .then(async response => {
        if (!response.ok) throw new Error("Unable to load approved chores");
        return response.json();
      })
      .then(data => { if (mounted) setChores(data); })
      .catch(error => { if (mounted) setMessage(String(error)); });
    return () => { mounted = false; };
  }, []);
  async function reverse(chore: ReversibleChore) {
    if (!window.confirm(`Reverse "${chore.taskName}" for ${chore.childName}? XP and Stars will be taken back, and spent coins become a debt. Cosmetic ownership stays intact.`)) return;
    setBusyId(chore.id);
    setMessage("");
    try {
      const response = await fetch(`/api/parent/completions/${encodeURIComponent(chore.id)}/reverse`, { method: "POST" });
      const body = await response.json();
      if (!response.ok) throw new Error(body.error || "Could not reverse this chore.");
      setMessage(`Reversed "${chore.taskName}". Balances and any debt have been reconciled.`);
      await load();
    } catch (error) { setMessage(error instanceof Error ? error.message : "Reversal failed"); }
    finally { setBusyId(null); }
  }
  return <details className="col-span-full min-w-0 rounded-2xl border border-village-border bg-village-card p-5">
    <summary className="cursor-pointer text-lg font-semibold text-village-text">Recently Approved Chores ({chores.length})</summary>
    <div className="mt-3">
    <p className="mb-4 text-sm text-village-muted">Reverse an accidental approval. Earned Avatar purchases remain owned; insufficient coins or Stars are recorded as debt.</p>
    <output aria-live="polite" className="block text-sm text-village-star">{message}</output>
    {chores.length === 0 && <p className="text-sm text-village-muted">No approved chores to review.</p>}
    <div className="grid gap-2 sm:grid-cols-2 xl:grid-cols-3">
      {chores.map(chore => <div key={chore.id} className="flex items-center justify-between gap-3 rounded-2xl bg-village-base p-3">
        <div className="min-w-0"><p className="break-words font-bold text-village-text">{chore.taskName}</p><p className="text-xs text-village-muted">{chore.childName} · {chore.starsAwarded ?? 0} Stars</p></div>
        <button type="button" disabled={!chore.canReverse || busyId !== null} title={chore.canReverse ? "Reverse approval" : "Older approval has no recorded XP snapshot"} onClick={() => void reverse(chore)} className="flex min-h-11 shrink-0 items-center gap-1 rounded-xl border border-village-danger px-3 text-xs font-bold text-village-danger disabled:opacity-40"><RotateCcw size={14} /> Reverse</button>
      </div>)}
    </div>
    </div>
  </details>;
}
