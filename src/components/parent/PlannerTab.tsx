"use client";

import React, { useState } from "react";
import { Plus, X, CheckCircle2 } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { Card } from "@/components/ui/Card";
import { calculateAgeProfile } from "@/lib/ageRules";
import { Child, Task, TaskAssignmentPayload } from "@/types";

const DAYS_OF_WEEK = [
  { id: 1, label: "Mon", full: "Monday" },
  { id: 2, label: "Tue", full: "Tuesday" },
  { id: 3, label: "Wed", full: "Wednesday" },
  { id: 4, label: "Thu", full: "Thursday" },
  { id: 5, label: "Fri", full: "Friday" },
  { id: 6, label: "Sat", full: "Saturday" },
  { id: 0, label: "Sun", full: "Sunday" },
];

interface PlannerTabProps {
  childrenList: Child[];
  tasks: Task[];
  assignments: TaskAssignmentPayload[];
  selectedChildId: string;
  onSelectChild: (id: string) => void;
  onToggleAssignment: (taskId: string, dayOfWeek: number) => void;
}

export function PlannerTab({
  childrenList,
  tasks,
  assignments,
  selectedChildId,
  onSelectChild,
  onToggleAssignment,
}: PlannerTabProps) {
  const [addingDayId, setAddingDayId] = useState<number | null>(null);

  const activeChild = childrenList.find((c) => c.id === selectedChildId);
  const ageProfile = activeChild?.dob ? calculateAgeProfile(new Date(activeChild.dob)) : null;

  return (
    <div className="space-y-6">
      <Card className="flex items-center justify-between p-4">
        <div className="flex items-center gap-3">
          <span className="text-xs font-bold text-village-muted uppercase tracking-widest">Select Child:</span>
          <div className="flex gap-2">
            {childrenList.map((c) => (
              <Button
                key={c.id}
                variant={selectedChildId === c.id ? "primary" : "secondary"}
                onClick={() => onSelectChild(c.id)}
              >
                <span>{c.avatar}</span> {c.name}
              </Button>
            ))}
          </div>
        </div>

        {activeChild && ageProfile && (
          <div className="text-right">
            <span className="text-xs font-bold text-village-primary bg-village-card px-3 py-1 rounded-full border border-village-focus">
              {ageProfile.stageName} ({ageProfile.ageYears} yrs)
            </span>
            <p className="text-[11px] text-village-muted mt-1">Recommended: Up to {ageProfile.maxDailyTasks} tasks/day</p>
          </div>
        )}
      </Card>

      <div className="grid grid-cols-1 md:grid-cols-7 gap-3">
        {DAYS_OF_WEEK.map((day) => {
          const dayAssignments = assignments.filter((a) => a.dayOfWeek === day.id);
          const isLimitExceeded = ageProfile ? dayAssignments.length > ageProfile.maxDailyTasks : false;

          return (
            <Card key={day.id} className="p-3 flex flex-col justify-between">
              <div>
                <div className="flex justify-between items-center mb-3 pb-2 border-b border-village-border">
                  <span className="font-bold text-sm text-village-text">{day.label}</span>
                  <span
                    className={`text-[10px] font-black px-2 py-0.5 rounded-full ${
                      isLimitExceeded ? "bg-village-card text-village-star border border-village-star" : "bg-village-hover text-village-muted"
                    }`}
                  >
                    {dayAssignments.length} / {ageProfile?.maxDailyTasks || 5}
                  </span>
                </div>

                <div className="space-y-2 min-h-35">
                  {dayAssignments.length === 0 ? (
                    <span className="text-[10px] text-village-muted block text-center py-6">No tasks set</span>
                  ) : (
                    dayAssignments.map((a) => (
                      <div key={a.id} className="bg-village-hover border border-village-border p-2 rounded-xl flex items-center justify-between text-xs">
                        <span className="flex items-center gap-1.5 truncate">
                          <span>{a.task.icon}</span> <strong className="truncate text-village-text">{a.task.title}</strong>
                        </span>
                        <button onClick={() => onToggleAssignment(a.taskId, day.id)} className="text-village-muted hover:text-village-danger transition ml-1">
                          <X className="w-3.5 h-3.5" />
                        </button>
                      </div>
                    ))
                  )}
                </div>
              </div>

              <Button
                variant="secondary"
                size="sm"
                className="w-full mt-3 bg-village-card hover:bg-village-card text-village-primary border-village-focus"
                onClick={() => setAddingDayId(day.id)}
              >
                <Plus className="w-4 h-4" /> Add Task
              </Button>
            </Card>
          );
        })}
      </div>

      {addingDayId !== null && (
        <div className="fixed inset-0 bg-black/80 backdrop-blur-md flex items-center justify-center p-4 z-50">
          <Card className="max-w-md w-full p-6">
            <div className="flex justify-between items-center mb-4 pb-3 border-b border-village-border">
              <div>
                <h3 className="text-xl font-bold flex items-center gap-2">
                  <span>📅</span> Add Tasks for {DAYS_OF_WEEK.find((d) => d.id === addingDayId)?.full}
                </h3>
                <p className="text-xs text-village-muted">Select chores for {activeChild?.name}</p>
              </div>
              <Button variant="ghost" onClick={() => setAddingDayId(null)}>
                <X className="w-5 h-5" />
              </Button>
            </div>

            <div className="space-y-2 max-h-80 overflow-y-auto pr-1">
              {tasks.map((task) => {
                const isAssigned = assignments.some(
                  (a) => a.taskId === task.id && a.dayOfWeek === addingDayId
                );
                return (
                  <button
                    key={task.id}
                    type="button"
                    onClick={() => onToggleAssignment(task.id, addingDayId)}
                    className={`w-full p-3 rounded-2xl border text-left flex items-center justify-between transition min-h-12 ${
                      isAssigned
                        ? "bg-village-card border-village-focus text-village-text"
                        : "bg-village-hover border-village-border text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <div className="flex items-center gap-3">
                      <span className="text-2xl">{task.icon}</span>
                      <div>
                        <h4 className="font-bold text-sm">{task.title}</h4>
                        <span className="text-[10px] text-village-star font-bold">⭐ {task.starValue} Stars</span>
                      </div>
                    </div>

                    {isAssigned ? (
                      <span className="text-xs font-bold bg-village-primary-hover text-village-on-primary px-2.5 py-1 rounded-lg flex items-center gap-1">
                        <CheckCircle2 className="w-3.5 h-3.5" /> Added
                      </span>
                    ) : (
                      <span className="text-xs font-bold bg-village-hover text-village-text px-2.5 py-1 rounded-lg flex items-center gap-1">
                        <Plus className="w-3.5 h-3.5" /> Add
                      </span>
                    )}
                  </button>
                );
              })}
            </div>

            <Button variant="primary" className="w-full mt-5" onClick={() => setAddingDayId(null)}>
              Done Managing Day
            </Button>
          </Card>
        </div>
      )}
    </div>
  );
}