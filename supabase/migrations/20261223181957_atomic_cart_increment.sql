-- Cart reliability: atomic, RLS-respecting add/increment.
-- This does not bypass listing visibility or cart ownership policies.
create or replace function public.increment_cart_item(p_listing_id uuid)
returns table(id uuid, quantity integer)
language plpgsql
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  if not public.listing_is_public(p_listing_id) then
    raise exception 'This listing is not currently available to add to cart'
      using errcode = '42501';
  end if;

  return query
  insert into public.cart_items(user_id, listing_id, quantity)
  values (auth.uid(), p_listing_id, 1)
  on conflict (user_id, listing_id)
  do update set quantity = least(public.cart_items.quantity + 1, 99)
  returning public.cart_items.id, public.cart_items.quantity;
end;
$$;

revoke all on function public.increment_cart_item(uuid) from public, anon;
grant execute on function public.increment_cart_item(uuid) to authenticated;

comment on function public.increment_cart_item(uuid) is
'ACTIVE CART INFRASTRUCTURE. Atomically adds/increments one public listing for auth.uid(); respects cart_items RLS. Not related to retired seller subscriptions.';
