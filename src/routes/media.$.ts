import { createFileRoute } from "@tanstack/react-router";

// Authorized public media delivery: the anon client can only sign objects that
// storage RLS (media_is_public) exposes — i.e. media linked to a published listing
// of an active seller, or an active seller's logo. Drafts/staged files 404.
export const Route = createFileRoute("/media/$")({
  server: {
    handlers: {
      GET: async ({ params }) => {
        const path = decodeURIComponent((params as { _splat?: string })._splat ?? "");
        if (!path || path.includes("..")) return new Response("Not found", { status: 404 });
        const { publicDb } = await import("@/lib/public-db.server");
        const { data, error } = await publicDb().storage.from("listing-media").createSignedUrl(path, 3600);
        if (error || !data?.signedUrl) return new Response("Not found", { status: 404, headers: { "cache-control": "no-store" } });
        return new Response(null, {
          status: 302,
          headers: { location: data.signedUrl, "cache-control": "public, max-age=1800" },
        });
      },
    },
  },
});
