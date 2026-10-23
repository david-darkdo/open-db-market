import { useEffect, useRef, useState } from "react";
import { Download, X } from "lucide-react";

type DeferredInstallPrompt = Event & {
  prompt: () => Promise<void>;
  userChoice: Promise<{ outcome: "accepted" | "dismissed"; platform: string }>;
};

const DISMISS_KEY = "zitro:pwa-install-dismissed-at";
const REMIND_AFTER_MS = 7 * 24 * 60 * 60 * 1000;

function isIos() {
  return /iPad|iPhone|iPod/.test(navigator.userAgent) ||
    (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1);
}

function isStandalone() {
  return window.matchMedia("(display-mode: standalone)").matches ||
    (navigator as Navigator & { standalone?: boolean }).standalone === true;
}

export function InstallEncouragement() {
  const [visible, setVisible] = useState(false);
  const [ios, setIos] = useState(false);
  const [canPrompt, setCanPrompt] = useState(false);
  const deferredPrompt = useRef<DeferredInstallPrompt | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    if (isStandalone()) return;
    const platformIsIos = isIos();
    setIos(platformIsIos);

    const lastDismissed = Number(localStorage.getItem(DISMISS_KEY) || 0);
    if (lastDismissed && Date.now() - lastDismissed < REMIND_AFTER_MS) return;

    const show = () => {
      setVisible(true);
      timer.current = setTimeout(() => setVisible(false), 4000);
    };

    const onBeforeInstall = (event: Event) => {
      event.preventDefault();
      deferredPrompt.current = event as DeferredInstallPrompt;
      setCanPrompt(true);
      show();
    };

    window.addEventListener("beforeinstallprompt", onBeforeInstall);
    // iOS browsers do not expose beforeinstallprompt. Show a short,
    // platform-specific encouragement and explain the browser's own menu.
    const delay = window.setTimeout(() => {
      if (platformIsIos || !deferredPrompt.current) show();
    }, 1800);

    return () => {
      window.removeEventListener("beforeinstallprompt", onBeforeInstall);
      window.clearTimeout(delay);
      if (timer.current) clearTimeout(timer.current);
    };
  }, []);

  const dismiss = () => {
    setVisible(false);
    localStorage.setItem(DISMISS_KEY, String(Date.now()));
    if (timer.current) clearTimeout(timer.current);
  };

  const install = async () => {
    if (ios) {
      window.alert(
        "Install Zitro Market from your browser menu:\n\n" +
        "Chrome on iPhone: tap the Share option or browser menu, then choose “Add to Home Screen” if available.\n\n" +
        "Safari: tap Share, then “Add to Home Screen”.\n\n" +
        "Follow the on-screen steps to add Zitro Market to your Home Screen."
      );
      dismiss();
      return;
    }

    const promptEvent = deferredPrompt.current;
    if (promptEvent) {
      await promptEvent.prompt();
      const choice = await promptEvent.userChoice;
      deferredPrompt.current = null;
      setCanPrompt(false);
      if (choice.outcome === "accepted") {
        localStorage.setItem(DISMISS_KEY, String(Date.now()));
      }
      setVisible(false);
      return;
    }

    // The browser may not have emitted beforeinstallprompt yet or may not
    // support a programmatic install prompt. Keep the app usable.
    window.alert("To install Zitro Market, open your browser menu and choose “Install app” or “Add to Home Screen”.");
    dismiss();
  };

  if (!visible) return null;

  return (
    <div
      role="status"
      aria-live="polite"
      className="fixed inset-x-3 bottom-[calc(4.75rem+env(safe-area-inset-bottom))] z-[60] mx-auto flex max-w-md items-center gap-3 rounded-2xl border border-ink-border bg-ink p-3 text-ink-foreground shadow-2xl animate-in slide-in-from-bottom-3"
    >
      <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-primary/15 text-primary">
        <Download className="size-5" />
      </span>
      <div className="min-w-0 flex-1">
        <p className="text-sm font-bold">Install Zitro Market</p>
        <p className="text-xs text-ink-muted">Add it to your Home Screen for quick access.</p>
      </div>
      <button type="button" onClick={() => void install()} className="shrink-0 rounded-lg bg-primary px-3 py-2 text-xs font-bold text-primary-foreground">
        {canPrompt ? "Install" : "How"}
      </button>
      <button type="button" aria-label="Dismiss install message" onClick={dismiss} className="grid size-7 shrink-0 place-items-center rounded-full text-ink-muted hover:bg-secondary">
        <X className="size-4" />
      </button>
    </div>
  );
}
