import { createFileRoute } from "@tanstack/react-router";

export const Route = createFileRoute("/sitemap.xml")({
  server: {
    handlers: {
      GET: async ({ request }) => {
        const origin = new URL(request.url).origin;
        const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");
        const urls = [
          `<url><loc>${origin}/</loc></url>`,
          `<url><loc>${origin}/search</loc></url>`,
        ];
        const xml = `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${urls.join("")}</urlset>`;
        return new Response(xml, { headers: { "Content-Type": "application/xml", "cache-control": "public, max-age=600" } });
      },
    },
  },
});
