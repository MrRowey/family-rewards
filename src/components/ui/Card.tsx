"use client";

import React from "react";
import { clsx } from "clsx";
import { twMerge } from "tailwind-merge";

interface CardProps extends React.HTMLAttributes<HTMLDivElement> {
  children: React.ReactNode;
  interactive?: boolean;
}

export function Card({ interactive = false, className, children, ...props }: CardProps) {
  return (
    <div
      className={twMerge(
        clsx(
          "bg-village-card text-village-text border border-village-border rounded-3xl p-6 shadow-xl transition",
          interactive && "cursor-pointer hover:bg-village-hover hover:border-village-border active:scale-95 transform hover:-translate-y-0.5",
          className
        )
      )}
      {...props}
    >
      {children}
    </div>
  );
}
