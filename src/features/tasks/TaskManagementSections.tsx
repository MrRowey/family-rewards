"use client";

import { groupByCategory } from "@/features/admin/groupByCategory";
import { CreateDialog } from "@/features/admin/CreateDialog";
import { EditChore } from "./EditChore";
import { ChoreScheduler } from "./ChoreScheduler";
import type React from "react";
import { X } from "lucide-react";
import type { NavigationMenu, ChildProfile, TaskItem, TaskAssignmentItem } from "@/features/admin/types";

interface TaskManagementSectionsProps {
  onTaskUpdated: () => Promise<void>;
  activeMenu: NavigationMenu;
  tasks: TaskItem[];
  taskSaveError: string;
  householdChildren: ChildProfile[];
  assignments: TaskAssignmentItem[];
  taskTitle: string;
  setTaskTitle: (value: string) => void;
  taskIcon: string;
  setTaskIcon: (value: string) => void;
  taskStarValue: number;
  setTaskStarValue: (value: number) => void;
  taskSubSteps: string[];
  setTaskSubSteps: (value: string[]) => void;
  schedChildId: string;
  setSchedChildId: (value: string) => void;
  handleCreateTask: (event: React.FormEvent) => Promise<void>;
  handleScheduleTask: (taskId: string, day: number, date?: string) => Promise<void>;
  handleDeleteAssignment: (id: string) => Promise<void>;
}

export function TaskManagementSections({ onTaskUpdated, activeMenu, tasks, taskSaveError, householdChildren, assignments, taskTitle, setTaskTitle, taskIcon, setTaskIcon, taskStarValue, setTaskStarValue, taskSubSteps, setTaskSubSteps, schedChildId, setSchedChildId, handleCreateTask, handleScheduleTask, handleDeleteAssignment }: TaskManagementSectionsProps) {
  return <>
{/* 3. TASK VAULT CREATION */}
          {activeMenu === "task_vault" && (
            <div className="space-y-5">
              <CreateDialog label="Add Chore">
              <form onSubmit={handleCreateTask} className="space-y-4">
                <div>
                  <label htmlFor="a11y-parent-page-tsx-1" className="block text-xs font-bold text-village-muted mb-1">Title</label>
                  <input id="a11y-parent-page-tsx-1"
                    type="text"
                    value={taskTitle}
                    onChange={(e) => setTaskTitle(e.target.value)}
                    required
                    placeholder="e.g. Put Away Laundry"
                    className="w-full bg-village-base border border-village-border p-3 rounded-2xl text-xs text-village-text"
                  />
                </div>
                <div className="grid grid-cols-2 gap-3">
                  <div>
                    <label htmlFor="a11y-parent-page-tsx-2" className="block text-xs font-bold text-village-muted mb-1">Icon Emoji</label>
                    <input id="a11y-parent-page-tsx-2"
                      type="text"
                      value={taskIcon}
                      onChange={(e) => setTaskIcon(e.target.value)}
                      className="w-full bg-village-base border border-village-border p-3 rounded-2xl text-xs text-center text-xl"
                    />
                  </div>
                  <div>
                    <label htmlFor="a11y-parent-page-tsx-3" className="block text-xs font-bold text-village-muted mb-1">Star Award</label>
                    <input id="a11y-parent-page-tsx-3"
                      type="number"
                      value={taskStarValue}
                      onChange={(e) => setTaskStarValue(Number(e.target.value))}
                      className="w-full bg-village-base border border-village-border p-3 rounded-2xl text-xs text-center font-bold text-village-star"
                    />
                  </div>
                </div>

                <div className="space-y-2 pt-2">
                  <label htmlFor="a11y-parent-page-tsx-4" className="block text-xs font-bold text-village-muted">Sub-Steps (Optional)</label>
                  {taskSubSteps.map((step, idx) => (
                    <div key={idx} className="flex gap-2">
                      <input
                        type="text"
                        value={step}
                        onChange={(e) => {
                          const updated = [...taskSubSteps];
                          updated[idx] = e.target.value;
                          setTaskSubSteps(updated);
                        }}
                        placeholder={`Step ${idx + 1}`}
                        className="flex-1 bg-village-base border border-village-border p-2.5 rounded-xl text-xs text-village-text"
                      />
                      <button
                        type="button"
                        onClick={() => setTaskSubSteps(taskSubSteps.filter((_, i) => i !== idx))}
                        className="p-2 text-village-danger"
                      >
                        <X className="w-4 h-4" />
                      </button>
                    </div>
                  ))}
                  <button
                    type="button"
                    onClick={() => setTaskSubSteps([...taskSubSteps, ""])}
                    className="text-xs font-extrabold text-village-primary"
                  >
                    + Add Step
                  </button>
                </div>

                <button
                  type="submit"
                  className="w-full bg-village-primary hover:bg-village-primary-hover font-black py-3 rounded-2xl text-xs text-village-on-primary shadow-lg shadow-indigo-600/30 transition min-h-[46px]"
                >
                  Save to Master Vault
                </button>
                <label className="block space-y-1 text-sm text-village-text">
                  <span>Category (optional)</span>
                  <input name="category" maxLength={60} className="block w-full rounded-lg border border-village-border bg-village-base p-2" />
                </label>
                <output className="block text-sm text-village-star">{taskSaveError}</output>
              </form>
              </CreateDialog>

              <div className="lg:col-span-2 space-y-4">
                <h3 className="font-black text-lg text-village-text">Master Chores ({tasks.length})</h3>
                <div className="grid grid-cols-[repeat(auto-fit,minmax(min(100%,15rem),1fr))] gap-3">
                  {groupByCategory(tasks).map(([category, entries]) => (
                <div className="contents" key={category}>
                  <h4 className="col-span-full text-sm font-semibold text-village-text">{category}</h4>
                  {entries.map((task) => (
                    <div key={task.id} className="min-w-0 bg-village-card border border-village-border p-3 rounded-2xl space-y-2 shadow-sm">
                      <div className="flex justify-between items-center gap-2">
                        <span className="text-2xl">{task.icon}</span>
                        <span className="shrink-0 text-xs font-bold bg-village-card text-village-star border border-village-star px-2 py-1 rounded-full">
                          +{task.starValue} Stars
                        </span>
                      </div>
                      <h4 className="break-words font-bold text-sm text-village-text">{task.title}</h4>
                      <EditChore task={task} onUpdated={onTaskUpdated} />
                      {task.subSteps && task.subSteps.length > 0 && (
                        <div className="break-words text-xs text-village-muted space-y-1 pt-2 border-t border-village-border">
                          {task.subSteps.map((st) => (
                            <p key={st.id}>• {st.title}</p>
                          ))}
                        </div>
                      )}
                    </div>
                  ))}
                </div>
                ))}
                </div>
              </div>
            </div>
          )}

          {activeMenu === "task_scheduler" && <ChoreScheduler profiles={householdChildren} tasks={tasks} assignments={assignments}
            childId={schedChildId} setChildId={setSchedChildId} addAssignment={handleScheduleTask} removeAssignment={handleDeleteAssignment} />}

  </>;
}
