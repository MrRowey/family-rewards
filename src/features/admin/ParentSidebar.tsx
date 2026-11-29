"use client";

import Image from "next/image";
import { ChevronDown, CheckSquare, Gift, Layers, Calendar, Users2, Eye, RotateCcw, Users, Sliders, BarChart3, FileText, RefreshCw, LogOut } from "lucide-react";
import type { NavigationMenu, SidebarCategory } from "./types";

interface ParentSidebarProps {
  activeMenu: NavigationMenu;
  setActiveMenu: (menu: NavigationMenu) => void;
  collapsedCategories: Record<SidebarCategory, boolean>;
  toggleCategory: (category: SidebarCategory) => void;
  totalPending: number;
  pendingRefunds: number;
  loadPortalData: () => Promise<void>;
  handleLogout: () => Promise<void>;
}

export function ParentSidebar({ activeMenu, setActiveMenu, collapsedCategories, toggleCategory, totalPending, pendingRefunds, loadPortalData, handleLogout }: ParentSidebarProps) {
  return (
<aside className="w-full sm:w-56 shrink-0 bg-village-card border-r border-village-border flex flex-col justify-between p-4 z-20 overflow-y-auto max-h-[40dvh] sm:max-h-none">
        <div className="space-y-4">
          <div className="flex flex-col sm:flex-row items-center gap-2 px-1 sm:px-3 py-2 border-b border-village-border pb-3">
            <div className="w-10 h-10 shrink-0 rounded-2xl bg-[#E2F3ED] flex items-center justify-center">
              <Image src="/branding/logo.svg" alt="" width={40} height={34} className="object-contain" />
            </div>
            <div>
              <h1 className="font-black text-xs sm:text-sm tracking-tight text-village-text">Little Heroes Village</h1>
              <p className="text-xs text-village-muted">Parent Hub</p>
            </div>
          </div>

          <nav className="space-y-2.5 text-xs font-bold">
            {/* 1. Approvals Category */}
            <div className="bg-village-base border border-village-border rounded-2xl overflow-hidden transition-all">
              <button
                type="button"
                aria-expanded={!collapsedCategories.approvals}
                onClick={() => toggleCategory("approvals")}
                className="w-full flex items-center justify-between px-3.5 py-2.5 text-[11px] uppercase font-black tracking-wider text-village-muted hover:text-village-text transition"
              >
                <span className="flex items-center gap-2">
                  <span>Approvals</span>
                  {totalPending > 0 && (
                    <span className="bg-village-primary text-village-on-primary text-[10px] font-black px-1.5 py-0.2 rounded-full">
                      {totalPending}
                    </span>
                  )}
                </span>
                <ChevronDown className={`w-3.5 h-3.5 transition-transform duration-200 ${collapsedCategories.approvals ? "-rotate-90" : "rotate-0"}`} />
              </button>

              {!collapsedCategories.approvals && (
                <div className="p-1.5 pt-0 space-y-1">
                  <button
                    aria-current={activeMenu === "task_approvals" ? "page" : undefined}
                    onClick={() => setActiveMenu("task_approvals")}
                    className={`w-full flex items-center justify-between px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "task_approvals"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <span className="flex items-center gap-2"><CheckSquare className="w-4 h-4" /> Review Requests</span>
                    {totalPending > 0 && (
                      <span className="bg-village-primary text-village-on-primary text-[10px] font-black px-1.5 py-0.2 rounded-full">{totalPending}</span>
                    )}
                  </button>
                </div>
              )}
            </div>

            {/* 2. Task Vault Category */}
            <div className="bg-village-base border border-village-border rounded-2xl overflow-hidden transition-all">
              <button
                type="button"
                aria-expanded={!collapsedCategories.vault}
                onClick={() => toggleCategory("vault")}
                className="w-full flex items-center justify-between px-3.5 py-2.5 text-[11px] uppercase font-black tracking-wider text-village-muted hover:text-village-text transition"
              >
                <span>Chores</span>
                <ChevronDown className={`w-3.5 h-3.5 transition-transform duration-200 ${collapsedCategories.vault ? "-rotate-90" : "rotate-0"}`} />
              </button>

              {!collapsedCategories.vault && (
                <div className="p-1.5 pt-0 space-y-1">
                  <button
                    aria-current={activeMenu === "task_vault" ? "page" : undefined}
                    onClick={() => setActiveMenu("task_vault")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "task_vault"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <Layers className="w-4 h-4" /> Chore Library
                  </button>
                  <button
                    aria-current={activeMenu === "task_scheduler" ? "page" : undefined}
                    onClick={() => setActiveMenu("task_scheduler")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "task_scheduler"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <Calendar className="w-4 h-4" /> Chore Scheduler
                  </button>
                </div>
              )}
            </div>

            {/* 3. Shop Category */}
            <div className="bg-village-base border border-village-border rounded-2xl overflow-hidden transition-all">
              <button
                type="button"
                aria-expanded={!collapsedCategories.shop}
                onClick={() => toggleCategory("shop")}
                className="w-full flex items-center justify-between px-3.5 py-2.5 text-[11px] uppercase font-black tracking-wider text-village-muted hover:text-village-text transition"
              >
                <span>Shop</span>
                <ChevronDown className={`w-3.5 h-3.5 transition-transform duration-200 ${collapsedCategories.shop ? "-rotate-90" : "rotate-0"}`} />
              </button>

              {!collapsedCategories.shop && (
                <div className="p-1.5 pt-0 space-y-1">
                  <button
                    aria-current={activeMenu === "shop_items" ? "page" : undefined}
                    onClick={() => setActiveMenu("shop_items")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "shop_items"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <Gift className="w-4 h-4" /> Shop Items
                  </button>
                  <button
                    aria-current={activeMenu === "shop_group" ? "page" : undefined}
                    onClick={() => setActiveMenu("shop_group")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "shop_group"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <Users2 className="w-4 h-4" /> Group Goals
                  </button>
                  <button
                    aria-current={activeMenu === "shop_visibility" ? "page" : undefined}
                    onClick={() => setActiveMenu("shop_visibility")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "shop_visibility"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <Eye className="w-4 h-4" /> Shop Planner
                  </button>
                  <button
                    aria-current={activeMenu === "shop_refunds" ? "page" : undefined}
                    onClick={() => setActiveMenu("shop_refunds")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "shop_refunds"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <RotateCcw className="w-4 h-4" /> Shop Refunds
                    {pendingRefunds > 0 && <span className="ml-auto rounded-full bg-village-primary px-2 text-village-on-primary">{pendingRefunds}</span>}
                  </button>
                </div>
              )}
            </div>

            {/* 4. Users Category */}
            <div className="bg-village-base border border-village-border rounded-2xl overflow-hidden transition-all">
              <button
                type="button"
                aria-expanded={!collapsedCategories.users}
                onClick={() => toggleCategory("users")}
                className="w-full flex items-center justify-between px-3.5 py-2.5 text-[11px] uppercase font-black tracking-wider text-village-muted hover:text-village-text transition"
              >
                <span>Users</span>
                <ChevronDown className={`w-3.5 h-3.5 transition-transform duration-200 ${collapsedCategories.users ? "-rotate-90" : "rotate-0"}`} />
              </button>

              {!collapsedCategories.users && (
                <div className="p-1.5 pt-0 space-y-1">
                  <button
                    aria-current={activeMenu === "user_children" ? "page" : undefined}
                    onClick={() => setActiveMenu("user_children")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "user_children"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <Users className="w-4 h-4" /> Child Profiles
                  </button>
                </div>
              )}
            </div>

            {/* 5. Admin Category */}
            <div className="bg-village-base border border-village-border rounded-2xl overflow-hidden transition-all">
              <button
                type="button"
                aria-expanded={!collapsedCategories.admin}
                onClick={() => toggleCategory("admin")}
                className="w-full flex items-center justify-between px-3.5 py-2.5 text-[11px] uppercase font-black tracking-wider text-village-muted hover:text-village-text transition"
              >
                <span>Admin</span>
                <ChevronDown className={`w-3.5 h-3.5 transition-transform duration-200 ${collapsedCategories.admin ? "-rotate-90" : "rotate-0"}`} />
              </button>

              {!collapsedCategories.admin && (
                <div className="p-1.5 pt-0 space-y-1">
                  <button
                    aria-current={activeMenu === "admin_settings" ? "page" : undefined}
                    onClick={() => setActiveMenu("admin_settings")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "admin_settings"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <Sliders className="w-4 h-4" /> Settings
                  </button>
                  <button
                    aria-current={activeMenu === "admin_analytics" ? "page" : undefined}
                    onClick={() => setActiveMenu("admin_analytics")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "admin_analytics"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <BarChart3 className="w-4 h-4" /> Family Stats
                  </button>
                  <button
                    aria-current={activeMenu === "admin_audit" ? "page" : undefined}
                    onClick={() => setActiveMenu("admin_audit")}
                    className={`w-full flex items-center gap-2 px-3 py-2 rounded-xl transition min-h-11 ${
                      activeMenu === "admin_audit"
                        ? "bg-village-primary text-village-on-primary"
                        : "text-village-muted hover:text-village-text hover:bg-village-hover"
                    }`}
                  >
                    <FileText className="w-4 h-4" /> Audit Log
                  </button>
                </div>
              )}
            </div>
          </nav>
        </div>

        <div className="space-y-2 pt-3 border-t border-village-border">
          <button
            onClick={loadPortalData}
            className="w-full flex items-center justify-center gap-2 py-2.5 bg-village-base hover:bg-village-hover border border-village-border rounded-2xl text-xs font-bold text-village-text transition"
          >
            <RefreshCw className="w-3.5 h-3.5 text-village-primary" /> Refresh Data
          </button>
          <button
            onClick={handleLogout}
            className="w-full flex items-center justify-center gap-2 py-2.5 bg-village-card hover:bg-village-hover border border-village-danger text-village-danger rounded-2xl text-xs font-black transition"
          >
            <LogOut className="w-3.5 h-3.5 text-village-danger" /> Return to Kiosk
          </button>
        </div>
      </aside>
  );
}
