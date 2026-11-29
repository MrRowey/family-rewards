"use client";

import React, { useState } from "react";
import { UserPlus, Trash2 } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { Card } from "@/components/ui/Card";
import { Child } from "@/types";

interface ChildrenTabProps {
  childrenList: Child[];
  onAddChild: (childData: { name: string; dob: string; avatar: string }) => void;
  onDeleteChild: (id: string, name: string) => void;
}

export function ChildrenTab({ childrenList, onAddChild, onDeleteChild }: ChildrenTabProps) {
  const [name, setName] = useState("");
  const [dob, setDob] = useState("");
  const [avatar, setAvatar] = useState("🦁");

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!name || !dob) return;
    onAddChild({ name, dob, avatar });
    setName("");
    setDob("");
  };

  return (
    <div className="grid grid-cols-1 lg:grid-cols-3 gap-8">
      <Card className="h-fit">
        <h2 className="text-xl font-bold mb-4 flex items-center gap-2">
          <UserPlus className="w-5 h-5 text-village-primary" /> Add Additional Child
        </h2>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div>
            <label htmlFor="a11y-parent-ChildrenTab-tsx-1" className="block text-xs font-semibold text-village-muted mb-1">Child&apos;s Name</label>
            <input id="a11y-parent-ChildrenTab-tsx-1"
              type="text"
              value={name}
              onChange={(e) => setName(e.target.value)}
              placeholder="e.g. Archie"
              className="w-full bg-village-hover border border-village-border rounded-xl px-4 py-3 text-sm focus:outline-none"
              required
            />
          </div>

          <div>
            <label htmlFor="a11y-parent-ChildrenTab-tsx-2" className="block text-xs font-semibold text-village-muted mb-1">Date of Birth</label>
            <input id="a11y-parent-ChildrenTab-tsx-2"
              type="date"
              value={dob}
              onChange={(e) => setDob(e.target.value)}
              className="w-full bg-village-hover border border-village-border rounded-xl px-4 py-3 text-village-text text-sm focus:outline-none"
              required
            />
          </div>

          <div>
            <div className="block text-xs font-semibold text-village-muted mb-1" id="child-avatar-emoji-label">Avatar Emoji</div>
            <div className="flex gap-2">
              {["🦁", "🐻", "🦊", "🦕", "🚀", "🦄"].map((e) => (
                <button
                  key={e}
                  type="button"
                  onClick={() => setAvatar(e)}
                  className={`text-2xl p-2 rounded-xl border min-h-12 min-w-12 ${
                    avatar === e ? "bg-village-primary border-village-focus" : "bg-village-hover border-village-border"
                  }`}
                >
                  {e}
                </button>
              ))}
            </div>
          </div>

          <Button type="submit" variant="primary" className="w-full">
            Save Family Profile
          </Button>
        </form>
      </Card>

      <div className="lg:col-span-2 space-y-4">
        <h2 className="text-xl font-bold">Family Profiles ({childrenList.length})</h2>
        <div className="space-y-3">
          {childrenList.map((child) => (
            <Card key={child.id} className="flex items-center justify-between p-4">
              <div className="flex items-center gap-4">
                <span className="text-4xl">{child.avatar}</span>
                <div>
                  <h3 className="font-bold text-lg">{child.name}</h3>
                  <p className="text-xs text-village-muted">
                    {child.dob ? `DOB: ${new Date(child.dob).toLocaleDateString()}` : `Stage: ${child.stageName || "Kiosk Profile"}`}
                  </p>
                </div>
              </div>
              <div className="flex items-center gap-4">
                <span className="text-village-star font-bold">⭐ {child.stars} Stars</span>
                <Button variant="danger" onClick={() => onDeleteChild(child.id, child.name)}>
                  <Trash2 className="w-5 h-5" />
                </Button>
              </div>
            </Card>
          ))}
        </div>
      </div>
    </div>
  );
}