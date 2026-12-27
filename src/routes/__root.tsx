import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import {
  Outlet,
  Link,
  createRootRouteWithContext,
  useRouter,
  useRouterState,
  HeadContent,
  Scripts,
  type ErrorComponentProps,
} from "@tanstack/react-router";
import { useEffect, Suspense, type ReactNode } from "react";

import appCss from "../styles.css?url";
import { reportLovableError } from "../lib/lovable-error-reporting";
import { SiteHeader, BottomNav } from "@/components/SiteHeader";
import { PageErrorState, triggerPageReload } from "@/components/PageErrorState";
import { AuthProvider } from "@/lib/auth";
import { ChristmasPromoPopup } from "@/components/ChristmasPromoPopup";
import { DiscoveryLocationProvider } from "@/lib/discovery-location";
import { PushNotificationAutoSync, PushNotificationOnboarding, PwaInstallStateManager } from "@/components/PushNotificationManager";
import { Toaster } from "@/components/ui/sonner";
import { initTheme } from "@/lib/theme";
import { captureReferralFromCurrentUrl, syncPendingReferralAttribution } from "@/lib/referrals";
import { captureMarketerFromCurrentUrl, syncPendingMarketerAttribution } from "@/lib/marketers";
import { supabase } from "@/integrations/supabase/client";

function NotFoundComponent() {
  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <div className="max-w-md text-center">
        <h1 className="text-7xl font-bold text-foreground">404</h1>
        <h2 className="mt-4 text-xl font-semibold text-foreground">Page not found</h2>
        <p className="mt-2 text-sm text-muted-foreground">
          The page you're looking for doesn't exist or has been moved.
        </p>
        <div className="mt-6">
          <Link
            to="/"
            search={{ category: '' }}
            className="inline-flex items-center justify-center rounded-md bg-primary px-4 py-2 text-sm font-medium text-primary-foreground transition-colors hover:bg-primary/90"
          >
            Go home
          </Link>
        </div>
      </div>
    </div>
  );
}

function ErrorComponent({ error, reset }: ErrorComponentProps) {
  console.error('[Root Error Boundary caught]', error);
  useEffect(() => {
    reportLovableError(error, { boundary: "tanstack_root_error_component" });
  }, [error]);

  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <PageErrorState
        title="This page didn't load"
        message="Something went wrong on our end. You can try refreshing or head back home."
        buttonLabel="Try again"
        secondaryHome
        hardHomeLink
        onReload={() => {
          if (typeof window !== 'undefined') {
            triggerPageReload();
            return;
          }
          reset();
        }}
        className="max-w-md py-0"
      />
    </div>
  );
}

export const Route = createRootRouteWithContext<{ queryClient: QueryClient }>()({
  head: () => ({
    meta: [
      { charSet: "utf-8" },
      { name: "viewport", content: "width=device-width, initial-scale=1, viewport-fit=cover" },
      { name: "theme-color", content: "#0c1017" },
      { name: "application-name", content: "Zitro Market" },
      { name: "apple-mobile-web-app-capable", content: "yes" },
      { name: "apple-mobile-web-app-status-bar-style", content: "black-translucent" },
      { name: "apple-mobile-web-app-title", content: "Zitro Market" },
      { property: "og:site_name", content: "Zitro Market" },
      { property: "og:type", content: "website" },
      { name: "twitter:card", content: "summary_large_image" },
    ],
    links: [
      {
        rel: "stylesheet",
        href: appCss,
      },
      { rel: "icon", href: "/favicon.ico", sizes: "any" },
      { rel: "icon", href: "/icon-192.png", type: "image/png", sizes: "192x192" },
      { rel: "icon", href: "/favicon-32x32.png", type: "image/png", sizes: "32x32" },
      { rel: "icon", href: "/favicon-16x16.png", type: "image/png", sizes: "16x16" },
      { rel: "apple-touch-icon", href: "/apple-touch-icon.png", sizes: "180x180" },
      { rel: "manifest", href: "/manifest.webmanifest" },
      { rel: "stylesheet", href: "https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:wght@400;500;600;700;800&family=Manrope:wght@400;500;600;700;800&display=swap" },
    ],
  }),
  shellComponent: RootShell,
  component: RootComponent,
  notFoundComponent: NotFoundComponent,
  errorComponent: ErrorComponent,
});

function RootShell({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <head>
        <HeadContent />
        <script
          dangerouslySetInnerHTML={{
            __html: `try{document.documentElement.classList.toggle('dark',localStorage.getItem('om-theme')!=='light')}catch(e){document.documentElement.classList.add('dark')}`,
          }}
        />
      </head>
      <body>
        {children}
        <Scripts />
      </body>
    </html>
  );
}

function RootComponent() {
  const { queryClient } = Route.useRouteContext();
  const router = useRouter();
  const pathname = useRouterState({ select: (s) => s.location.pathname });
  const isConversationRoute = pathname.startsWith("/conversation/");
  useEffect(() => {
    initTheme();
    void captureReferralFromCurrentUrl();
    void captureMarketerFromCurrentUrl();
  }, []);

  return (
    <QueryClientProvider client={queryClient}>
      <AuthProvider
        onChange={(ev) => {
          if (ev === "SIGNED_IN" || ev === "SIGNED_OUT") {
            router.invalidate();
          }
          if (ev !== "SIGNED_OUT") {
            if (ev === "SIGNED_IN" || ev === "USER_UPDATED") {
              queryClient.invalidateQueries({
                predicate: (query) => {
                  const head = String(query.queryKey[0] ?? "");
                  return (
                    head.startsWith("my-") ||
                    head.startsWith("seller-") ||
                    head.startsWith("user-") ||
                    head.startsWith("is-") ||
                    head.startsWith("cart-") ||
                    head.startsWith("wallet") ||
                    head.startsWith("listing-like") ||
                    head.startsWith("showroom-follow") ||
                    head.startsWith("notifications")
                  );
                },
              });
            }
            supabase.auth
              .getUser()
              .then(({ data }) => {
                if (data?.user?.id) {
                  void syncPendingReferralAttribution(data.user.id);
                  void syncPendingMarketerAttribution(data.user.id);
                }
              })
              .catch(() => {});
          }
        }}
      >
        <ChristmasPromoPopup pathname={pathname} />
        <PushNotificationAutoSync />
        <PushNotificationOnboarding />
        <PwaInstallStateManager />
        <DiscoveryLocationProvider>
          <a
            href="#main-content"
            className="sr-only focus:not-sr-only focus:absolute focus:z-50 focus:bg-card focus:p-4 focus:text-foreground"
          >
            Skip to content
          </a>
          <SiteHeader />
          <div id="main-content" tabIndex={-1} className={isConversationRoute ? "" : "pb-16 md:pb-0"}>
            <Suspense fallback={null}>
              <Outlet />
            </Suspense>
          </div>
          <BottomNav />
          <Toaster />
        </DiscoveryLocationProvider>
      </AuthProvider>
    </QueryClientProvider>
  );
}
