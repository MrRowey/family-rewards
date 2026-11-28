"use client";

import React from "react";
import { clsx } from "clsx";
import { twMerge } from "tailwind-merge";

interface ButtonProps extends React.ButtonHTMLAttributes<HTMLButtonElement> {
  variant?: "primary" | "secondary" | "danger" | "ghost" | "success";
  size?: "sm" | "md" | "lg";
  children: React.ReactNode;
}

export function Button({
  variant = "primary",
  size = "md",
  className,
  children,
  ...props
}: ButtonProps) {
  const baseStyles =
    "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-village-focus font-bold rounded-2xl transition active:scale-95 disabled:opacity-50 disabled:pointer-events-none flex items-center justify-center gap-2 min-h-[48px] min-w-[48px]";

  const variants = {
    primary: "bg-village-primary hover:bg-village-primary-hover text-village-on-primary shadow-lg",
    secondary: "bg-village-hover hover:bg-village-card text-village-text border border-village-border",
    danger: "bg-village-danger/10 hover:bg-village-danger/20 text-village-danger border border-village-danger/20",
    success: "bg-village-success/10 hover:bg-village-success/20 text-village-success border border-village-success/20",
    ghost: "text-village-muted hover:text-village-text hover:bg-village-hover/50",
  };

  const sizes = {
    sm: "px-3 py-2 text-xs",
    md: "px-5 py-3 text-sm",
    lg: "px-6 py-4 text-base",
  };

  return (
    <button
      className={twMerge(clsx(baseStyles, variants[variant], sizes[size], className))}
      {...props}
    >
      {children}
    </button>
  );
}