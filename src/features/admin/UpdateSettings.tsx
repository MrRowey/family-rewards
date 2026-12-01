"use client";
import { useState } from "react";
import type { z } from "zod";
import type { hostStatusSchema } from "@/lib/update-status";

type Status = z.infer<typeof hostStatusSchema>;
export function UpdateSettings() {
  const [status, setStatus] = useState<Status | null>(null);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("Check for a host-verified release.");
  async function refresh() {
    setBusy(true);
    try {
      const response = await fetch("/api/parent/update-status", { cache: "no-store" });
      if (!response.ok) throw new Error();
      const data = await response.json();
      setStatus(data.status);
      setMessage(data.status ? "Installation status refreshed." : "Host update service not configured.");
    } catch { setStatus(null); setMessage("Unable to read installation status."); }
    finally { setBusy(false); }
  }
  async function approve() {
    if (!status?.available || !window.confirm("Request this exact release? The host administrator must verify and execute the update.")) return;
    setBusy(true);
    try {
      const response = await fetch("/api/parent/update-status", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ confirm: true, checksum: status.available.checksum }) });
      if (!response.ok) throw new Error();
      setMessage("Update requested. Awaiting host administrator.");
    } catch { setMessage("Request rejected or already pending. Refresh status."); }
    finally { setBusy(false); }
  }
  return <section aria-labelledby="update-heading" className="space-y-4 rounded-xl border border-village-border bg-village-card p-5 sm:p-6">
    <h3 id="update-heading" className="text-lg font-semibold">Software updates</h3>
    <output className="block text-sm text-village-muted">{message}</output>
    {status && <div className="space-y-2"><p>Installed: {status.installed}</p><p>Host status: {status.phase}</p>
      {status.phase === "rollback-running" && <p>Recovering the previous version in an isolated installation. Do not restart the original application.</p>}
      {status.phase === "rollback-ready" && <p>Recovery is healthy on the host at localhost:3302. Ask the host administrator to verify household data and arrange cutover. The original installation must remain stopped.</p>}
      {status.phase === "recovery-required" && <p>Update interrupted or recovery failed. Contact the host administrator. Do not restart the original application or request another update.</p>}
      {status.available ? <><p>Available: {status.available.version}</p><p className="whitespace-pre-wrap break-words text-sm">{status.available.notes}</p>
        <button type="button" disabled={busy || status.phase !== "idle"} onClick={approve} className="min-h-11 rounded-lg bg-village-primary px-4 text-village-on-primary">Request update</button></> : <p>No staged update.</p>}
    </div>}
    <button type="button" disabled={busy} onClick={refresh} className="min-h-11 rounded-lg border border-village-border px-4">Refresh update status</button>
  </section>;
}
