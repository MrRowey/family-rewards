"use client";

import { useId, useRef, type ReactNode } from "react";
import { Plus, X } from "lucide-react";

export function CreateDialog({ label, children, showPlus = true }: { label: string; children: ReactNode; showPlus?: boolean }) {
  const dialog = useRef<HTMLDialogElement>(null);
  const titleId = useId();

  return (
    <>
      <button type="button" onClick={() => dialog.current?.showModal()}
        className="inline-flex min-h-11 items-center gap-2 rounded-lg bg-village-primary px-4 font-semibold text-village-on-primary hover:bg-village-primary-hover">
        {showPlus && <Plus size={18} />} {label}
      </button>
      <dialog ref={dialog} aria-labelledby={titleId}
        className="fixed inset-0 m-auto max-h-[90dvh] w-[min(32rem,calc(100%-2rem))] overflow-y-auto rounded-xl border border-village-border bg-village-card p-5 text-village-text backdrop:bg-black/65">
        <header className="mb-4 flex items-center justify-between gap-4">
          <h3 id={titleId} className="text-lg font-semibold">{label}</h3>
          <button type="button" aria-label="Close dialog" onClick={() => dialog.current?.close()}
            className="grid min-h-11 min-w-11 place-items-center rounded-lg hover:bg-village-hover">
            <X size={20} />
          </button>
        </header>
        {children}
      </dialog>
    </>
  );
}
