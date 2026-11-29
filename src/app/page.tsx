"use client";

import { useKioskSettings } from "@/hooks/useKioskSettings";
import { useState, useEffect, useCallback, useRef } from "react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { Lock, Star, ChevronRight, User } from "lucide-react";
import AvatarDisplay from "@/components/AvatarDisplay";
import PinPadModal from "@/components/ui/PinPadModal";
import { Child } from "@/types";

export default function HomePage() {
  const { config: kioskConfig } = useKioskSettings(false);
  const router = useRouter();
  const [loading, setLoading] = useState(true);
  const lastHubTap = useRef(0);
  const handleHubIconTap = () => {
    const now = Date.now();
    if (now - lastHubTap.current <= 1000) {
      lastHubTap.current = 0;
      window.location.reload();
      return;
    }
    lastHubTap.current = now;
  };
  const [children, setChildren] = useState<Child[]>([]);
  const [selectionError, setSelectionError] = useState("");
  const [selectingChild, setSelectingChild] = useState<string | null>(null);

  const selectChild = async (childId: string) => {
    if (selectingChild) return;
    setSelectingChild(childId);
    setSelectionError("");
    try {
      const response = await fetch("/api/kiosk/select-child", { method: "POST",
        headers: { "Content-Type": "application/json" }, body: JSON.stringify({ childId }) });
      if (!response.ok) throw new Error("Could not open the child profile.");
      router.push(`/kid/${encodeURIComponent(childId)}`);
    } catch (error) { setSelectionError(error instanceof Error ? error.message : "Could not select child."); }
    finally { setSelectingChild(null); }
  };
  const [showPinModal, setShowPinModal] = useState(false);
  const [currentTime, setCurrentTime] = useState<string>("");
  const [currentDate, setCurrentDate] = useState<string>("");

  useEffect(() => {
    const updateClock = () => {
      const now = new Date();
      setCurrentTime(
        now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" })
      );
      setCurrentDate(
        now.toLocaleDateString([], {
          weekday: "long",
          month: "short",
          day: "numeric",
        })
      );
    };

    updateClock();
    const interval = setInterval(updateClock, 1000);
    return () => clearInterval(interval);
  }, []);

  const loadData = useCallback(async () => {
    try {
      const res = await fetch("/api/children", { cache: "no-store" });
      if (res.ok) {
        const data = await res.json();
        setChildren(data);
      }
    } catch (err) {
      console.error("Failed to load family data", err);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    fetch("/api/config")
      .then((res) => res.json())
      .then((data) => {
        if (!data.isConfigured) {
          router.push("/setup");
        } else {
          loadData();
        }
      })
      .catch((err) => {
        console.error("Failed to fetch config:", err);
        setLoading(false);
      });
  }, [router, loadData]);

  useEffect(() => {
    const timer = window.setInterval(() => {
      if (!document.hidden) void loadData();
    }, 5 * 60 * 1000);
    return () => window.clearInterval(timer);
  }, [loadData]);

  if (loading) {
    return (
      <div className="min-h-screen bg-village-base flex flex-col items-center justify-center text-village-text p-4">
        <div className="relative w-16 h-16 mb-4">
          <div className="absolute inset-0 rounded-full border-4 border-village-border" />
          <div className="w-16 h-16 border-4 border-village-focus border-t-transparent rounded-full animate-spin" />
        </div>
        <p className="font-extrabold tracking-wide text-village-muted animate-pulse text-lg">
          Loading Little Heroes Village...
        </p>
      </div>
    );
  }

  return (
    <main data-large-kiosk-text={kioskConfig.largeKioskText} data-reduced-motion={kioskConfig.reducedMotion} className="village-kiosk min-h-screen relative overflow-hidden bg-village-base text-village-text p-6 sm:p-10 select-none touch-manipulation flex flex-col justify-between">
      {/* Ambient background glows */}
      <div className="pointer-events-none absolute -top-40 left-1/2 -translate-x-1/2 w-[700px] h-[350px] bg-village-primary/10 blur-[140px] rounded-full" />
      <div className="pointer-events-none absolute -bottom-40 right-10 w-[500px] h-[300px] bg-village-star/10 blur-[130px] rounded-full" />

      {/* Top Bar */}
      <header className="relative z-10 flex flex-wrap gap-3 justify-between items-center bg-village-card backdrop-blur-xl border border-village-focus p-5 sm:p-6 rounded-3xl shadow-2xl">
        <div className="flex items-center gap-4">
          <button type="button" onClick={handleHubIconTap} aria-label="Village refresh shortcut: double tap to reload" title="Double tap to refresh kiosk" className="w-12 h-12 rounded-2xl bg-[#E2F3ED] flex items-center justify-center shadow-lg shadow-black/20 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-village-focus touch-manipulation">
            <Image src="/branding/logo.svg" alt="" width={48} height={40} className="object-contain" />
          </button>
          <div>
            <h1 className="text-2xl sm:text-3xl font-black tracking-tight text-village-text flex items-center gap-2">
              Little Heroes Village
            </h1>
            <p className="text-xs sm:text-sm text-village-muted font-medium">
              Tap your profile to start earning stars
            </p>
          </div>
        </div>

        {/* Live Clock & Parent Mode Button */}
        <div className="flex items-center gap-4 sm:gap-6">
          <div className="hidden sm:flex flex-col items-end border-r border-village-border pr-6">
            <span className="text-2xl font-black tracking-tight text-village-text">
              {currentTime}
            </span>
            <span className="text-xs text-village-muted font-semibold uppercase tracking-wider">
              {currentDate}
            </span>
          </div>

          <button
            onClick={() => setShowPinModal(true)}
            className="group flex items-center gap-2.5 bg-village-hover hover:bg-village-hover border border-village-border text-village-text font-bold px-4 sm:px-5 py-3 rounded-2xl transition-all active:scale-95 shadow-md min-h-[48px]"
            aria-label="Parent Mode"
          >
            <Lock className="w-4 h-4 text-village-muted group-hover:text-village-primary transition-colors" />
            <span className="text-sm">Parent Mode</span>
          </button>
        </div>
      </header>

      {/* Main Content Area */}
      <section className="relative z-10 my-auto py-8">
        {children.length === 0 ? (
          <div className="bg-village-card backdrop-blur-xl border border-village-focus p-10 sm:p-14 rounded-3xl text-center max-w-lg mx-auto shadow-2xl">
            <div className="w-20 h-20 bg-village-card border border-village-focus rounded-3xl flex items-center justify-center mx-auto mb-6">
              <span className="text-5xl">👋</span>
            </div>
            <h2 className="text-3xl font-black text-village-text">Welcome!</h2>
            <p className="text-village-muted text-base mt-2 mb-8 leading-relaxed">
              No child profiles found yet. Switch over to Parent Mode to set up your family chores and reward cards.
            </p>
            <button
              onClick={() => setShowPinModal(true)}
              className="w-full bg-village-primary hover:bg-village-primary-hover font-black px-6 py-4 rounded-2xl text-village-on-primary shadow-xl shadow-black/10 transition-all active:scale-95 min-h-[52px] text-lg flex items-center justify-center gap-2"
            >
              Open Parent Dashboard <ChevronRight className="w-5 h-5" />
            </button>
          </div>
        ) : (
          <div className="max-w-6xl mx-auto">
            <div className="text-center mb-8">
              <h2 className="text-3xl sm:text-4xl font-black tracking-tight text-village-text">
                Who is checking in?
              </h2>
              <p className="text-village-muted text-sm mt-1">
                Select your avatar to view today&apos;s quests
              </p>
            </div>

            {selectionError && <p role="alert" className="mb-4 text-center text-village-danger">{selectionError}</p>}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 sm:gap-5">
              {children.map((child) => (
                <button
                  key={child.id}
                  onClick={() => void selectChild(child.id)}
                  disabled={selectingChild !== null}
                  className="group relative bg-village-card hover:bg-village-hover active:bg-village-hover backdrop-blur-xl border border-village-focus hover:border-village-focus p-4 sm:p-5 rounded-3xl transition-all duration-300 transform hover:-translate-y-1 active:scale-[0.98] shadow-2xl flex flex-row items-center gap-3 sm:gap-4 text-left overflow-hidden min-h-[150px]"
                >
                  {/* Subtle top edge highlight */}
                  <div className="absolute inset-x-0 top-0 h-1 bg-linear-to-r from-transparent via-village-primary to-transparent group-hover:via-village-primary transition-opacity" />

                  {/* Avatar rendering */}
                  <div className="relative shrink-0">
                    {child.avatarConfig ? (
                      <AvatarDisplay theme={child.avatarTheme} config={child.avatarConfig} seed={child.id} fallbackEmoji={child.avatar} size={112} />
                    ) : child.avatar && child.avatar.startsWith("/") ? (
                      <div className="w-24 h-24 sm:w-28 sm:h-28 rounded-3xl overflow-hidden ring-4 ring-village-focus group-hover:ring-village-focus shadow-xl transition-all">
                        <Image
                          src={child.avatar}
                          alt={child.name}
                          width={112}
                          height={112}
                          unoptimized
                          className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-300"
                        />
                      </div>
                    ) : child.avatar ? (
                      <div className="w-24 h-24 sm:w-28 sm:h-28 rounded-3xl bg-village-hover border border-village-focus flex items-center justify-center text-6xl shadow-xl group-hover:scale-105 transition-transform duration-300">
                        {child.avatar}
                      </div>
                    ) : (
                      <div className="w-24 h-24 sm:w-28 sm:h-28 rounded-3xl bg-village-hover border border-village-focus flex items-center justify-center shadow-xl">
                        <User className="w-12 h-12 text-village-muted" />
                      </div>
                    )}
                  </div>

                  <div className="min-w-0 flex-1 flex flex-col items-start justify-center">
                  {/* Name */}
                  <h3 className="text-xl sm:text-2xl font-black text-village-text tracking-tight group-hover:text-village-primary transition-colors">
                    {child.name}
                  </h3>

                  {/* Star Badge */}
                   {kioskConfig.showPickerStars && (<div className="mt-3 inline-flex items-center gap-2 bg-village-card border border-village-star px-4 py-1.5 rounded-full shadow-inner">
                    <Star className="w-4 h-4 text-village-star fill-village-star" />
                    <span className="text-base font-black text-village-star">
                      {child.stars} {child.stars === 1 ? "Star" : "Stars"}
                    </span>
                  </div>)}
                  </div>
                </button>
              ))}
            </div>
          </div>
        )}
      </section>

      {/* Footer / Status bar */}
      <footer className="relative z-10 flex justify-between items-center text-xs text-village-muted font-semibold px-2 py-4">
        <span>Little Heroes Village</span>
        <span className="flex items-center gap-2">
          <span className="w-2 h-2 rounded-full bg-village-success animate-pulse" />
          Kiosk Online
        </span>
      </footer>

      {showPinModal && (
        <PinPadModal
          onSuccess={() => {
            setShowPinModal(false);
            router.push("/parent");
          }}
          onClose={() => setShowPinModal(false)}
        />
      )}
    </main>
  );
}