"use client";

import { useKioskSettings } from "@/hooks/useKioskSettings";
import { useState, useEffect, useRef, use } from "react";
import { useRouter } from "next/navigation";
import confetti from "canvas-confetti";
import { sounds } from "@/lib/sound";

import { KidDashboard, type Child, type Task } from "@/components/kiosk/KidDashboard";

export default function KidKioskPage({ params }: { params: Promise<{ childId: string }> }) {
  const { config: kioskConfig } = useKioskSettings(true);
  const resolvedParams = use(params);
  const { childId } = resolvedParams;
  const router = useRouter();

  const [child, setChild] = useState<Child | null>(null);
  const [tasks, setTasks] = useState<Task[]>([]);
  const [checkedSubsteps, setCheckedSubsteps] = useState<Record<string, boolean>>({});
  const submission = useRef(false);
  const completionVersion = useRef(0);
  const [submitting, setSubmitting] = useState(false);
  const [completionMessage, setCompletionMessage] = useState("");
  const [waitingTasks, setWaitingTasks] = useState<Task[]>([]);
  const [doneTasks, setDoneTasks] = useState<Task[]>([]);
  const [syncError, setSyncError] = useState(false);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let version = 0;
    async function loadData() {
      if (document.hidden) return;
      const latestRequest = ++version;
      const completionAtStart = completionVersion.current;
      try {
        const [childRes, taskRes, compRes] = await Promise.all([
          fetch("/api/children", { cache: "no-store" }),
          fetch(`/api/task-assignments?childId=${childId}&day=today`, { cache: "no-store" }),
          fetch(`/api/task-completions?childId=${childId}&date=today`, { cache: "no-store" }),
        ]);

        if (!childRes.ok || !taskRes.ok || !compRes.ok) throw new Error("Could not refresh chores.");
        const [children, assignments, completions]: [
          Child[], { task: Task }[], { status: string; taskId: string; task?: Task }[],
        ] = await Promise.all([childRes.json(), taskRes.json(), compRes.json()]);
        if (latestRequest !== version || completionAtStart !== completionVersion.current) return;

        const pending = new Set(completions.filter((item) => item.status === "PENDING").map((item) => item.taskId));
        const approved = new Set(completions.filter((item) => item.status === "APPROVED").map((item) => item.taskId));
        const scheduled = new Map(assignments.map(({ task }) => [task.id, task]));
        const profile = children.find((item) => item.id === childId) ?? null;
        if (profile && profile.avatarConfig === null) {
          router.replace(`/child/${encodeURIComponent(childId)}/avatar`);
          return;
        }
        setChild(profile);
        const records = new Map(completions.flatMap((item) => item.task ? [[item.taskId, item.task] as const] : []));
        const taskDetails = (ids: Set<string>) => [...ids].flatMap((id) => {
          const task = scheduled.get(id) ?? records.get(id);
          return [task ?? { id, title: "Chore details unavailable", icon: "📋", starValue: 0 }];
        });
        setWaitingTasks(taskDetails(pending));
        setDoneTasks(taskDetails(approved));

        setTasks([...scheduled.values()].filter((task) => !pending.has(task.id) && !approved.has(task.id)));
        setSyncError(false);
      } catch (err) {
        if (latestRequest === version) setSyncError(true);
        console.error("Failed to load kiosk data", err);
      } finally {
        if (latestRequest === version) setLoading(false);
      }
    }

    void loadData();
    const timer = window.setInterval(loadData, 10000);
    window.addEventListener("focus", loadData);
    document.addEventListener("visibilitychange", loadData);
    return () => {
      version++;
      window.clearInterval(timer);
      window.removeEventListener("focus", loadData);
      document.removeEventListener("visibilitychange", loadData);
    };
  }, [childId, router]);

  const toggleSubstep = (substepId: string) => {
    if (kioskConfig.soundEffects) sounds.playPop();
    setCheckedSubsteps((prev) => ({ ...prev, [substepId]: !prev[substepId] }));
  };

  const handleCompleteChore = async (taskId: string) => {
    if (submission.current) return;
    submission.current = true;
    setSubmitting(true);
    setCompletionMessage("");
    try {
      const res = await fetch("/api/task-completions", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ childId, taskId }),
      });

      if (!res.ok) throw new Error("Could not submit chore.");
      if (res.ok) {
        completionVersion.current++;
        setCompletionMessage("Chore sent for approval.");
        if (kioskConfig.soundEffects) sounds.playSuccessChime();
        if (!kioskConfig.reducedMotion) confetti({
          disableForReducedMotion: true,
          particleCount: 60,
          spread: 70,
          origin: { y: 0.7 },
        });
        const submittedTask = tasks.find((task) => task.id === taskId);
        if (submittedTask) setWaitingTasks((previous) => [...previous.filter((task) => task.id !== taskId), submittedTask]);
        setTasks((prev) => prev.filter((t) => t.id !== taskId));
      }
    } catch {
      setCompletionMessage("Could not submit this chore. Try again.");
    } finally {
      submission.current = false;
      setSubmitting(false);
    }
  };

  if (loading || !child || child.id !== childId) {
    return (
      <div className="village-kiosk min-h-screen bg-village-base flex flex-col items-center justify-center text-village-text">
        <div className="w-16 h-16 border-4 border-village-focus border-t-transparent rounded-full animate-spin mb-4" />
        <p className="font-bold text-village-muted">{syncError ? "Could not load chores. Trying again…" : !loading ? "Child profile unavailable" : "Opening Dashboard…"}</p>
      </div>
    );
  }

  return <KidDashboard key={child.id} child={child} tasks={tasks} waitingTasks={waitingTasks} doneTasks={doneTasks} checkedSubsteps={checkedSubsteps} submitting={submitting} syncError={syncError} completionMessage={completionMessage} kioskConfig={kioskConfig} navigate={path => router.push(path)} toggleSubstep={toggleSubstep} handleCompleteChore={handleCompleteChore} />;
}
