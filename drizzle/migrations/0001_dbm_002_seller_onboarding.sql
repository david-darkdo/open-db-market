alter table public.storefronts add column if not exists identity_type text not null default 'personal';
alter table public.storefronts add constraint storefronts_identity_type_chk check (identity_type in ('personal','business'));
alter table public.sellers add constraint sellers_whatsapp_e164_chk check (whatsapp_e164 ~ '^\+[1-9][0-9]{7,14}$') not valid;
create unique index if not exists product_families_seller_slug_uq on public.product_families(seller_id, slug);
create unique index if not exists storefronts_slug_uq on public.storefronts(slug);
create unique index if not exists sellers_owner_uq on public.sellers(owner_id);

create or replace function public.create_seller_identity(
  p_mode public.seller_mode, p_niche_id uuid, p_identity text, p_display_name text, p_slug text,
  p_whatsapp text, p_city text, p_state text, p_tagline text default null, p_bio text default null)
returns uuid language plpgsql set search_path to 'public' as $$
declare sid uuid; s text := public.slugify(p_slug);
begin
  if auth.uid() is null then raise exception 'AUTH_REQUIRED'; end if;
  if exists (select 1 from public.sellers where owner_id = auth.uid()) then raise exception 'ALREADY_SELLER: this account already has a seller identity'; end if;
  if p_identity not in ('personal','business') then raise exception 'INVALID_FIELD: identity'; end if;
  if char_length(btrim(coalesce(p_display_name,''))) < 2 or char_length(p_display_name) > 80 then raise exception 'INVALID_FIELD: display_name'; end if;
  if s is null or char_length(s) < 3 or char_length(s) > 60 then raise exception 'INVALID_FIELD: slug'; end if;
  if exists (select 1 from public.storefronts where slug = s) then raise exception 'SLUG_TAKEN: that showroom link is taken'; end if;
  if p_whatsapp !~ '^\+[1-9][0-9]{7,14}$' then raise exception 'INVALID_FIELD: whatsapp'; end if;
  if btrim(coalesce(p_city,'')) = '' or btrim(coalesce(p_state,'')) = '' then raise exception 'INVALID_FIELD: location'; end if;
  insert into public.sellers (owner_id, mode, niche_id, whatsapp_e164) values (auth.uid(), p_mode, p_niche_id, p_whatsapp) returning id into sid;
  insert into public.storefronts (seller_id, display_name, slug, city, state, tagline, bio, identity_type)
    values (sid, btrim(p_display_name), s, btrim(p_city), p_state, nullif(btrim(coalesce(p_tagline,'')),''), nullif(btrim(coalesce(p_bio,'')),''), p_identity);
  return sid;
end $$;
revoke all on function public.create_seller_identity(public.seller_mode, uuid, text, text, text, text, text, text, text, text) from public, anon;
grant execute on function public.create_seller_identity(public.seller_mode, uuid, text, text, text, text, text, text, text, text) to authenticated;