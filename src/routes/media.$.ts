import { createFileRoute } from "@tanstack/react-router";
import { isCloudinaryPath, SIZES, type DeliverySize } from "@/lib/media-policy";

// Authorized public media delivery. The anon client only sees media rows/objects that
// RLS (media_is_public) exposes — media linked to a published listing of an active
// seller, or an active seller's logo. Drafts, staged files and evidence 404.
// Legacy storage objects and Cloudinary assets share this single policy.
export const Route = createFileRoute("/media/$")({
  server: {
    handlers: {
      GET: async ({ params, request }) => {
        const path = decodeURIComponent((params as { _splat?: string })._splat ?? "");
        if (!path || path.includes("..")) return new Response("Not found", { status: 404 });
        const notFound = () => new Response("Not found", { status: 404, headers: { "cache-control": "no-store" } });
        const { publicDb } = await import("@/lib/public-db.server");
        const db = publicDb();
        if (isCloudinaryPath(path)) {
          const { readCloudinaryConfig, signedDeliveryUrl } = await import("@/lib/cloudinary.server");
          const cfg = readCloudinaryConfig();
          if (!cfg) return notFound();
          const { data } = await db.from("media_assets").select("cloudinary_public_id,resource_type,delivery_type").eq("storage_path", path).maybeSingle();
          if (!data?.cloudinary_public_id || !data.resource_type) return notFound();
          const requestedSize = new URL(request.url).searchParams.get("size");
          const size: DeliverySize = requestedSize && Object.prototype.hasOwnProperty.call(SIZES, requestedSize) ? (requestedSize as DeliverySize) : "card";
          const location = await signedDeliveryUrl(cfg, { publicId: data.cloudinary_public_id, resourceType: data.resource_type as "image" | "video", size, deliveryType: data.delivery_type });
          return new Response(null, { status: 302, headers: { location, "cache-control": "public, max-age=600, s-maxage=600" } });
        }
        const visible = await db.from('media_assets').select('id').eq('storage_path',path).maybeSingle();
        if (!visible.data) return notFound();
        const { data, error } = await db.storage.from("listing-media").createSignedUrl(path, 3600);
        if (error || !data?.signedUrl) return notFound();
        return new Response(null, { status: 302, headers: { location: data.signedUrl, "cache-control": "public, max-age=600, s-maxage=600" } });
      },
    },
  },
});
