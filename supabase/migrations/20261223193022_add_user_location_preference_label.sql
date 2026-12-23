alter table public.user_location_preferences
  add column if not exists location_label text;
