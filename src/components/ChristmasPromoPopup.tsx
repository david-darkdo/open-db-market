import { useEffect, useState } from "react";
import { useAuth } from "@/lib/auth";

const PROMO_IMAGE =
  "https://res.cloudinary.com/lw0zczk9/image/upload/v1798386440/openmarkets/09c51cb2-356e-4d55-abac-ec065de14282/6dcb524f-10ae-4069-a88e-05e5240fb391.png";
const SESSION_KEY = "zitro-christmas-promo-seen-v2";
const AUTH_PATHS = ["/auth", "/auth/callback"];

export function ChristmasPromoPopup({ pathname }: { pathname: string }) {
  const { user, loading } = useAuth();
  const [open, setOpen] = useState(false);

  useEffect(() => {
    if (typeof window === "undefined" || loading) return;
    if (AUTH_PATHS.some((path) => pathname === path || pathname.startsWith(path + "/"))) {
      setOpen(false);
      return;
    }
    if (window.sessionStorage.getItem(SESSION_KEY) === "1") return;

    const timer = window.setTimeout(() => {
      if (window.sessionStorage.getItem(SESSION_KEY) !== "1") {
        window.sessionStorage.setItem(SESSION_KEY, "1");
        setOpen(true);
      }
    }, 30_000);

    return () => window.clearTimeout(timer);
  }, [pathname, loading]);

  useEffect(() => {
    if (!open) return;
    const previousOverflow = document.body.style.overflow;
    document.body.style.overflow = "hidden";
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

  const handleCta = () => {
    setOpen(false);
    if (!user) window.location.assign("/auth?mode=up");
  };

  return (
    <div
      className="fixed inset-0 z-[100] flex items-center justify-center bg-slate-950/75 p-3 backdrop-blur-md sm:p-6"
      role="presentation"
      onMouseDown={(event) => {
        if (event.target === event.currentTarget) setOpen(false);
      }}
    >
      <section
        aria-modal="true"
        aria-labelledby="zitro-christmas-promo-title"
        role="dialog"
        className="relative w-full max-w-[760px] overflow-hidden rounded-2xl shadow-2xl"
      >
        <h2 id="zitro-christmas-promo-title" className="sr-only">
          Buy what you need and start selling to nearby customers
        </h2>
        <button
          type="button"
          onClick={() => setOpen(false)}
          aria-label="Close promotion"
          className="absolute right-2 top-2 z-20 grid size-10 place-items-center rounded-full border border-white/70 bg-slate-950/75 text-2xl leading-none text-white shadow-lg transition hover:bg-slate-950"
        >
          ×
        </button>
        <img
          src={PROMO_IMAGE}
          alt="Buy everything you need and start selling your products to nearby customers today."
          className="block max-h-[78vh] w-full object-contain"
          fetchPriority="high"
        />
        <div className="flex justify-center bg-slate-950/95 px-4 py-3 sm:py-4">
          <button
            type="button"
            onClick={handleCta}
            className="min-h-11 rounded-full bg-orange-500 px-7 py-3 text-sm font-extrabold uppercase tracking-wide text-white shadow-lg transition hover:bg-orange-600 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-white"
          >
            {user ? "Continue browsing" : "Create your free account"}
          </button>
        </div>
      </section>
    </div>
  );
}
