"use client";

import React from "react";
import { CheckCircle2, AlertCircle, X } from "lucide-react";

interface ToastProps {
  message: string;
  type?: "success" | "error";
  onClose: () => void;
}

export function Toast({ message, type = "success", onClose }: ToastProps) {
  return (
    <div className="fixed bottom-4 right-4 left-4 sm:left-auto sm:bottom-6 sm:right-6 sm:max-w-md z-50 flex items-center gap-3 bg-village-card border border-village-border px-5 py-4 rounded-2xl shadow-2xl animate-in fade-in slide-in-from-bottom-5">
      {type === "success" ? (
        <CheckCircle2 className="w-5 h-5 text-village-success" />
      ) : (
        <AlertCircle className="w-5 h-5 text-village-danger" />
      )}
      <span role={type === "error" ? "alert" : "status"} className="min-w-0 flex-1 break-words text-sm font-bold text-village-text">{message}</span>
      <button
        onClick={onClose}
        type="button"
        aria-label="Dismiss notification"
        className="ml-2 shrink-0 text-village-muted hover:text-village-text p-1 rounded-lg min-h-12 min-w-12 flex items-center justify-center focus-visible:outline-2 focus-visible:outline-village-focus"
      >
        <X className="w-4 h-4" />
      </button>
    </div>
  );
}