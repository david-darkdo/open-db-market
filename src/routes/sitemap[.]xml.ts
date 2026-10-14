import { createFileRoute } from "@tanstack/react-router";

export const Route = createFileRoute("/sitemap.xml")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const origin = new URL(request.url).origin;
        const { publicDb } = await import("@/lib/public-db.server");
        const sb = publicDb();
        const [{ data: listings }, { data: stores }] = await Promise.all([
          sb.from("listings").select("slug,updated_at").eq("status", "published").limit(5000),
          sb.from("storefronts").select("slug,updated_at").limit(5000),
        ]);
        const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");
        const urls = [
          `<url><loc>${origin}/</loc></url>`,
          `<url><loc>${origin}/search</loc></url>`,
          ...(stores ?? []).map((s) => `<url><loc>${esc(`${origin}/s/${s.slug}`)}</loc><lastmod>${s.updated_at}</lastmod></url>`),
          ...(listings ?? []).map((l) => `<url><loc>${esc(`${origin}/p/${l.slug}`)}</loc><lastmod>${l.updated_at}</lastmod></url>`),
        ];
        const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${urls.join("")}</urlset>`;
        return new Response(xml, { headers: { "Content-Type": "application/xml", "cache-control": "public, max-age=600" } });
      },
    },
  },
});
