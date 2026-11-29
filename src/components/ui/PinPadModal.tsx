"use client";

import React, { useEffect, useState, useRef, useCallback } from "react";
import { X, Delete, Lock } from "lucide-react";

interface PinPadModalProps {
  onSuccess: () => void;
  onClose: () => void;
}

export default function PinPadModal({ onSuccess, onClose }: PinPadModalProps) {
  const [pinLength, setPinLength] = useState<number | null | undefined>(undefined);

  useEffect(() => {
    const controller = new AbortController();
    async function loadPinLength() {
      try {
        const response = await fetch("/api/config", { cache: "no-store", signal: controller.signal });
        if (!response.ok) throw new Error();
        const { parentPinLength } = await response.json();
        if (!controller.signal.aborted) {
          setPinLength(Number.isInteger(parentPinLength) && parentPinLength >= 4 && parentPinLength <= 8 ? parentPinLength : null);
        }
      } catch {
        if (!controller.signal.aborted) setPinLength(null);
      }
    }
    void loadPinLength();
    return () => controller.abort();
  }, []);

  const [pin, setPin] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const submitting = useRef(false);
  const dialogRef = useRef<HTMLDialogElement>(null);
  const canSubmit = pinLength !== undefined && (pinLength === null ? pin.length >= 4 : pin.length === pinLength);

  const handleDigit = useCallback((digit: string) => {
    if (submitting.current || pinLength === undefined) return;
    setPin((prev) => prev.length < (pinLength ?? 8) ? prev + digit : prev);
    setError(null);
  }, [pinLength]);

  const handleDelete = useCallback(() => {
    if (submitting.current) return;
    setPin((prev) => prev.slice(0, -1));
    setError(null);
  }, []);

  const handleSubmit = useCallback(async () => {
    if (submitting.current || !canSubmit) return;
    submitting.current = true;
    setLoading(true);
    setError(null);

    try {
      const res = await fetch("/api/auth/verify-pin", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ pin }),
      });

      const data = await res.json();

      if (res.ok) {
        onSuccess();
      } else {
        setError(data.error || "Invalid PIN");
        setPin("");
      }
    } catch {
      setError("Network error. Try again.");
    } finally {
      submitting.current = false;
      setLoading(false);
    }
  }, [canSubmit, pin, onSuccess]);

  useEffect(() => {
    const previous = document.activeElement;
    const dialog = dialogRef.current;
    if (dialog && !dialog.open) dialog.showModal();
    return () => {
      if (dialog?.open) dialog.close();
      if (previous instanceof HTMLElement && previous.isConnected) previous.focus();
    };
  }, []);

  useEffect(() => {
    function handleKey(event: KeyboardEvent) {
      if (event.defaultPrevented || event.isComposing || event.ctrlKey || event.metaKey || event.altKey) return;
      const key = event.key;
      if (!/^[0-9]$/.test(key) && !["Backspace", "Delete", "Enter", "Escape"].includes(key)) return;
      event.preventDefault();
      if (event.repeat || submitting.current) return;
      if (key === "Escape") onClose();
      else if (key === "Enter") void handleSubmit();
      else if (key === "Backspace" || key === "Delete") handleDelete();
      else handleDigit(key);
    }
    window.addEventListener("keydown", handleKey);
    return () => window.removeEventListener("keydown", handleKey);
  }, [handleDigit, handleDelete, handleSubmit, onClose]);

  return (
    <dialog ref={dialogRef} aria-label="Parent Verification" onCancel={(event) => { event.preventDefault(); if (!submitting.current) onClose(); }} className="fixed inset-0 m-auto max-h-[calc(100dvh-2rem)] w-[calc(100%-2rem)] max-w-sm overflow-y-auto rounded-3xl border border-village-border bg-village-card p-6 text-village-text shadow-2xl select-none backdrop:bg-black/80 backdrop:backdrop-blur-md">
        <div className="flex justify-between items-center mb-6">
          <div className="flex items-center gap-2">
            <Lock className="w-5 h-5 text-village-primary" />
            <h2 className="font-bold text-lg">Parent Verification</h2>
          </div>
          <button
            onClick={onClose}
            disabled={loading}
            aria-label="Close parent verification"
            className="p-2 border border-village-border disabled:opacity-50 text-village-muted hover:text-village-text rounded-xl bg-village-hover transition min-h-12 min-w-12 flex items-center justify-center"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        {error && (
          <div role="alert" className="bg-village-danger/10 border border-village-danger/20 text-village-danger text-xs font-bold p-3 rounded-xl text-center mb-4">
            {error}
          </div>
        )}

        <div className="flex justify-center gap-2 mb-6 min-h-6">
          {Array.from({ length: pinLength === undefined ? 0 : pinLength ?? Math.max(pin.length, 4) }).map((_, i) => (
            <div
              key={i}
              className={`w-4 h-4 rounded-full border border-village-border ${
                i < pin.length ? "bg-village-primary border-village-primary" : "bg-village-hover"
              }`}
            />
          ))}
        </div>

        <div className="grid grid-cols-3 gap-3 mb-4">
          {["1", "2", "3", "4", "5", "6", "7", "8", "9"].map((digit) => (
            <button
              key={digit}
              onClick={() => handleDigit(digit)}
              disabled={loading || pinLength === undefined}
              className="h-16 border border-village-border disabled:opacity-50 bg-village-hover hover:bg-village-card text-village-text font-bold text-2xl rounded-2xl transition active:scale-95 flex items-center justify-center"
            >
              {digit}
            </button>
          ))}
          <button
            onClick={handleDelete}
            disabled={loading}
            aria-label="Delete last digit"
            className="h-16 border border-village-border disabled:opacity-50 bg-village-hover hover:bg-village-card text-village-text font-bold text-xl rounded-2xl transition active:scale-95 flex items-center justify-center"
          >
            <Delete className="w-6 h-6" />
          </button>
          <button
            onClick={() => handleDigit("0")}
            disabled={loading || pinLength === undefined}
            className="h-16 border border-village-border disabled:opacity-50 bg-village-hover hover:bg-village-card text-village-text font-bold text-2xl rounded-2xl transition active:scale-95 flex items-center justify-center"
          >
            0
          </button>
          <button
            onClick={handleSubmit}
            disabled={loading || !canSubmit}
            className="h-16 bg-village-primary hover:bg-village-primary-hover text-village-on-primary font-bold text-base rounded-2xl transition active:scale-95 disabled:opacity-50 flex items-center justify-center"
          >
            OK
          </button>
        </div>
    </dialog>
  );
}