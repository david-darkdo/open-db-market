import { useEffect, useState } from "react";
import { useNavigate } from "@tanstack/react-router";
import { useAuth } from "@/lib/auth";

const PROMO_IMAGE =
  "https://res.cloudinary.com/lw0zczk9/image/authenticated/s--VguhE4Hb--/c_limit,w_640,f_auto,q_auto/openmarkets/09c51cb2-356e-4d55-abac-ec065de14282/bf32596f-3214-43ea-b5ee-123519a05159";
const SESSION_KEY = "zitro-christmas-promo-seen-v3";
const AUTH_PATHS = ["/auth", "/auth/callback"];
const EXIT_DURATION_MS = 500;

export function ChristmasPromoPopup({ pathname }: { pathname: string }) {
  const { user, loading } = useAuth();
  const navigate = useNavigate();
  const [open, setOpen] = useState(false);
  const [closing, setClosing] = useState(false);

  useEffect(() => {
    if (typeof window === "undefined" || loading) return;
    if (AUTH_PATHS.some((path) => pathname === path || pathname.startsWith(path + "/"))) {
      setOpen(false);
      setClosing(false);
      return;
    }
    if (window.sessionStorage.getItem(SESSION_KEY) === "1") return;

    const timer = window.setTimeout(() => {
      if (window.sessionStorage.getItem(SESSION_KEY) !== "1") {
        window.sessionStorage.setItem(SESSION_KEY, "1");
        setClosing(false);
        setOpen(true);
      }
    }, 60_000);

    return () => window.clearTimeout(timer);
  }, [pathname, loading]);

  useEffect(() => {
    if (!open) return;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const onKeyDown = (event: KeyboardEvent) => {
      if (event.key === "Escape") closePopup();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => {
      document.body.style.overflow = previousOverflow;
      window.removeEventListener("keydown", onKeyDown);
    };
  }, [open]);

  const closePopup = () => {
    if (closing) return;
    setClosing(true);
    window.setTimeout(() => {
      setOpen(false);
      setClosing(false);
    }, EXIT_DURATION_MS);
  };

  if (!open) return null;

  return (
    <div
      className="fixed inset-0 z-[100] flex items-center justify-center p-3 sm:p-6"
      role="presentation"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) closePopup();
      }}
    >
      <style>{`
        @keyframes zitroPromoEnter {
          from { transform: translate3d(0, -110vh, 0); }
          to { transform: translate3d(0, 0, 0); }
        }
        @keyframes zitroPromoExit {
          from { transform: translate3d(0, 0, 0); }
          to { transform: translate3d(0, 110vh, 0); }
        }
        .zitro-promo-enter {
          animation: zitroPromoEnter 650ms cubic-bezier(0.16, 1, 0.3, 1) both;
        }
        .zitro-promo-exit {
          animation: zitroPromoExit 500ms cubic-bezier(0.7, 0, 0.84, 0) both;
        }
        @media (prefers-reduced-motion: reduce) {
          .zitro-promo-enter, .zitro-promo-exit { animation-duration: 1ms; }
        }
      `}</style>
      <section
        aria-modal="true"
        aria-labelledby="zitro-christmas-promo-title"
        role="dialog"
        style={{ width: "min(760px, 60vh, calc(100vw - 1.5rem))" }}
        className={`relative shrink-0 ${closing ? "zitro-promo-exit" : "zitro-promo-enter"}`}
      >
        <h2 id="zitro-christmas-promo-title" className="sr-only">
          List your products, reach buyers near and far, and discover products from sellers near and far
        </h2>
        <button
          type="button"
          onClick={closePopup}
          aria-label="Close promotion"
          className="absolute right-2 top-2 z-20 grid size-10 place-items-center rounded-full border border-white/70 bg-slate-950/75 text-2xl leading-none text-white shadow-lg transition hover:bg-slate-950"
        >
          ×
        </button>
        <div className="relative mx-auto w-full">
          <img
            src={PROMO_IMAGE}
            alt="Your products. More customers. List your products and reach buyers near and far. Discover products and buy from sellers near and far. Join Zitro Market."
            className="block h-auto w-full"
            fetchPriority="high"
          />
          <button
            type="button"
            aria-label="Join Zitro Market"
            onClick={() => {
              if (user) {
                closePopup();
                return;
              }
              closePopup();
              navigate({ to: "/auth", search: { mode: "up" }, replace: false });
            }}
            className="absolute left-[20.6%] top-[92.2%] z-10 h-[6.7%] w-[59%] rounded-full bg-transparent"
          />
        </div>
      </section>
    </div>
  );
}
