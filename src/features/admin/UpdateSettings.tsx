"use client";

import { useState } from "react";

export function UpdateSettings() {
  const [status, setStatus] = useState<{ version: string | null } | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(false);
  async function refresh() {
    setBusy(true);
    setError(false);
    try {
      const response = await fetch("/api/parent/update-status", { cache: "no-store" });
      if (!response.ok) throw new Error("Status unavailable");
      setStatus(await response.json());
    } catch {
      setStatus(null);
      setError(true);
    } finally {
      setBusy(false);
    }
  }
  return (
    <section aria-labelledby="update-heading" className="space-y-4 rounded-xl border border-village-border bg-village-card p-5 sm:p-6">
      <h3 id="update-heading" className="text-lg font-semibold">Software updates</h3>
      <p className="text-sm text-village-text">Updates are managed by your installation administrator. A verified host backup and explicit approval are required before installing an update.</p>
      <p role="status" className="text-sm text-village-muted">{busy ? "Checking installation…" : error ? "Unable to read installation status." : status ? "Installed release: " + (status.version ?? "Unknown (not supplied by host)") : "Check your installed release."}</p>
      <button type="button" disabled={busy} onClick={refresh} className="min-h-11 rounded-lg bg-village-primary px-4 text-sm font-semibold text-village-on-primary">Check installation status</button>
      <p className="text-sm text-village-muted">Update availability and progress are not connected to this dashboard yet.</p>
    </section>
  );
}
