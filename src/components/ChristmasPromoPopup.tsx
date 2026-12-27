import { useEffect, useRef, useState } from "react";
import { X } from "lucide-react";
import { useRouterState } from "@tanstack/react-router";
import { useAuth } from "@/lib/auth";

const CAMPAIGN_SEEN_KEY = "zitro-christmas-promo-seen";
const CAMPAIGN_STARTED_KEY = "zitro-christmas-promo-started-at";
const CAMPAIGN_DELAY_MS = 60_000;

export function ChristmasPromoPopup() {
  const { user } = useAuth();
  const pathname = useRouterState({ select: (state) => state.location.pathname });
  const [open, setOpen] = useState(false);
  const closeButtonRef = useRef<HTMLButtonElement>(null);

  useEffect(() => {
    if (typeof window === "undefined") return;

    try {
      if (window.sessionStorage.getItem(CAMPAIGN_SEEN_KEY) === "1") return;

      let startedAt = Number(window.sessionStorage.getItem(CAMPAIGN_STARTED_KEY));
      if (!Number.isFinite(startedAt) || startedAt <= 0) {
        startedAt = Date.now();
        window.sessionStorage.setItem(CAMPAIGN_STARTED_KEY, String(startedAt));
      }

      // Keep the sign-in and registration screen unobstructed. The original
      // 60-second visit timer continues while a visitor moves between routes.
      if (pathname === "/auth" || pathname.startsWith("/auth/")) return;

      const remaining = Math.max(0, CAMPAIGN_DELAY_MS - (Date.now() - startedAt));
      const timer = window.setTimeout(() => {
        window.sessionStorage.setItem(CAMPAIGN_SEEN_KEY, "1");
        setOpen(true);
      }, remaining);

      return () => window.clearTimeout(timer);
    } catch {
      // If storage is unavailable, fail gracefully and keep the storefront usable.
      return;
    }
  }, [pathname]);

  useEffect(() => {
    if (!open) return;

    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    closeButtonRef.current?.focus();

    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") setOpen(false);
    };
    window.addEventListener("keydown", onKeyDown);

    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", onKeyDown);
    };
  }, [open]);

  if (!open) return null;

  const handleJoin = () => {
    if (user) {
      setOpen(false);
      return;
    }
    window.location.assign("/auth?mode=up");
  };

  return (
    <div
      className="fixed inset-0 z-[120] flex items-center justify-center bg-slate-950/65 p-2 backdrop-blur-md sm:p-5"
      role="presentation"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) setOpen(false);
      }}
    >
      <section
        aria-label="Zitro Market Christmas promotion"
        aria-modal="true"
        role="dialog"
        className="relative w-[min(96vw,1100px,126svh)] max-h-[86svh] overflow-hidden rounded-[18px] border border-white/70 bg-[#082b70] shadow-[0_28px_100px_rgba(0,0,0,0.55)] sm:rounded-[24px]"
        onMouseDown={(event) => event.stopPropagation()}
      >
        <img
          src="/christmas-marketplace-popup.webp"
          alt="Merry Christmas from Zitro Market. Buy everything you need or start selling your products to nearby customers today."
          className="block h-auto max-h-[86svh] w-full object-contain"
          width="1536"
          height="1024"
          decoding="async"
        />

        <button
          ref={closeButtonRef}
          type="button"
          aria-label="Close Christmas promotion"
          onClick={() => setOpen(false)}
          className="absolute right-[0.7%] top-[1.2%] z-10 grid h-[8.5%] w-[6.2%] min-h-8 min-w-8 place-items-center rounded-full text-white outline-none transition hover:bg-white/20 focus-visible:ring-4 focus-visible:ring-white"
        >
          <X className="h-[58%] w-[58%] drop-shadow-md" strokeWidth={3} />
        </button>

        <button
          type="button"
          onClick={handleJoin}
          aria-label={user ? "Close promotion and continue shopping" : "Join Zitro Market"}
          className="absolute bottom-[2.8%] left-[26.2%] z-10 h-[12.5%] w-[47.5%] rounded-full bg-transparent outline-none transition hover:bg-white/10 focus-visible:ring-4 focus-visible:ring-white/90"
        />
      </section>
    </div>
  );
}
