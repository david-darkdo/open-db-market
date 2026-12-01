-- Add an independently configurable public call number without changing WhatsApp contact data.
ALTER TABLE public.sellers
  ADD COLUMN IF NOT EXISTS call_phone_e164 text;

COMMENT ON COLUMN public.sellers.call_phone_e164 IS
  'Optional independent public call number in E.164 format; application falls back to whatsapp_e164 when null.';

-- Supports seller-scoped historical engagement aggregation without loading events into the browser.
CREATE INDEX IF NOT EXISTS marketplace_events_seller_created_at_idx
  ON public.marketplace_events (seller_id, created_at DESC);
