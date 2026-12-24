import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useCallback, useEffect, useMemo, useState } from 'react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import {
  addToCartFn,
  clearCartFn,
  getCartFn,
  CART_SELECT,
  mapCartItemRow,
  removeCartItemFn,
  setCartQtyFn,
  type CartItemRow,
} from '@/lib/cart.functions';

export async function fetchUserCart(userId: string): Promise<CartItemRow[]> {
  // Preserve the original dual-path read: server function first, then the
  // authenticated browser Supabase client under cart_items owner RLS. The
  // fallback is also used when the server function incorrectly returns an
  // empty array while the signed-in browser session can see its saved rows.
  try {
    const rows = await getCartFn();
    if (Array.isArray(rows) && rows.length > 0) return rows;
  } catch {
    // Continue through the authenticated browser client below.
  }

  const { data, error } = await supabase
    .from('cart_items')
    .select(CART_SELECT)
    .eq('user_id', userId)
    .order('created_at');
  if (error) {
    // Last fallback: preserve any valid server result if the browser read fails.
    try {
      const rows = await getCartFn();
      if (Array.isArray(rows)) return rows;
    } catch {
      // Surface the actual browser query error below.
    }
    throw new Error(error.message);
  }
  return (data ?? []).map(mapCartItemRow);
}

export function useCartItems() {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['cart', user?.id ?? 'guest'],
    enabled: !!user?.id,
    // Cart contents are transactional user data: always refresh on entry so an
    // earlier empty cache can never mask a successful add from another page.
    staleTime: 0,
    refetchOnMount: 'always',
    refetchOnWindowFocus: true,
    retry: 2,
    queryFn: () => fetchUserCart(user!.id),
  });
}

export function useCartMembership(listingId: string | undefined) {
  const { user } = useAuth();
  const qc = useQueryClient();
  // Use the same cart query as the cart page. This was the original source of
  // truth and keeps product-card membership in sync with the vendor-grouped cart.
  const { data: items = [] } = useCartItems();
  const [pending, setPending] = useState(false);
  const [justAdded, setJustAdded] = useState(false);

  const existing = listingId ? items.find((i) => i.listing_id === listingId) : undefined;
  useEffect(() => {
    if (existing && justAdded) setJustAdded(false);
  }, [existing, justAdded]);

  const inCart = !!existing || justAdded;
  const quantity = existing?.quantity ?? (justAdded ? 1 : 0);

  const syncAllCartCaches = useCallback(() => {
    if (!user?.id) return;
    void qc.invalidateQueries({ queryKey: ['cart', user.id] });
    void qc.invalidateQueries({ queryKey: ['cart-count', user.id] });
  }, [qc, user?.id]);

  const addOrIncrement = useCallback(async () => {
    if (!listingId) return undefined;
    if (!user) {
      toast.info('Sign in to add products to your cart.');
      return undefined;
    }
    if (pending) return undefined;
    setPending(true);
    const cartKey = ['cart', user.id];
    const countKey = ['cart-count', user.id];
    const prevCart = qc.getQueryData<CartItemRow[]>(cartKey);
    const prevCount = qc.getQueryData<number>(countKey);

    if (prevCart && existing) {
      qc.setQueryData<CartItemRow[]>(cartKey, prevCart.map((row) =>
        row.listing_id === listingId
          ? { ...row, quantity: Math.min(99, row.quantity + 1) }
          : row
      ));
    } else if (!existing && typeof prevCount === 'number') {
      qc.setQueryData<number>(countKey, prevCount + 1);
    }

    try {
      const result = await addToCartFn({ data: { listingId } });
      if (!existing) setJustAdded(true);
      toast.success(existing ? 'Updated quantity in your cart.' : 'Added to your cart.');
      syncAllCartCaches();
      return result;
    } catch (e) {
      if (prevCart !== undefined) qc.setQueryData(cartKey, prevCart);
      if (prevCount !== undefined) qc.setQueryData(countKey, prevCount);
      toast.error(e instanceof Error ? e.message : 'Could not add to cart. Please try again.');
      return undefined;
    } finally {
      setPending(false);
    }
  }, [listingId, user, pending, qc, existing, syncAllCartCaches]);

  return { inCart, quantity, pending, addOrIncrement };
}

export function useCartMutations() {
  const { user } = useAuth();
  const qc = useQueryClient();
  const cartKey = useMemo(() => ['cart', user?.id ?? 'guest'], [user?.id]);
  const countKey = useMemo(() => ['cart-count', user?.id], [user?.id]);

  const sync = useCallback(() => {
    void qc.invalidateQueries({ queryKey: cartKey });
    void qc.invalidateQueries({ queryKey: countKey });
  }, [qc, cartKey, countKey]);

  const setQuantity = useCallback(
    async (itemId: string, nextQty: number) => {
      if (!user) return;
      const qty = Math.floor(nextQty);
      const prev = qc.getQueryData<CartItemRow[]>(cartKey);
      const prevCount = qc.getQueryData<number>(countKey);

      if (prev) {
        if (qty <= 0) {
          const next = prev.filter((x) => x.item_id !== itemId);
          qc.setQueryData<CartItemRow[]>(cartKey, next);
          qc.setQueryData<number>(countKey, next.length);
        } else {
          qc.setQueryData<CartItemRow[]>(
            cartKey,
            prev.map((x) => (x.item_id === itemId ? { ...x, quantity: Math.min(qty, 99) } : x))
          );
        }
      }

      try {
        await setCartQtyFn({ data: { itemId, quantity: qty } });
        sync();
      } catch (e) {
        if (prev !== undefined) qc.setQueryData(cartKey, prev);
        if (prevCount !== undefined) qc.setQueryData(countKey, prevCount);
        toast.error(e instanceof Error ? e.message : 'Could not update quantity.');
      }
    },
    [user, qc, cartKey, countKey, sync]
  );

  const removeItem = useCallback(
    async (itemId: string) => {
      if (!user) return;
      const prev = qc.getQueryData<CartItemRow[]>(cartKey);
      const prevCount = qc.getQueryData<number>(countKey);
      if (prev) {
        const next = prev.filter((x) => x.item_id !== itemId);
        qc.setQueryData<CartItemRow[]>(cartKey, next);
        qc.setQueryData<number>(countKey, next.length);
      }
      try {
        await removeCartItemFn({ data: { itemId } });
        sync();
      } catch (e) {
        if (prev !== undefined) qc.setQueryData(cartKey, prev);
        if (prevCount !== undefined) qc.setQueryData(countKey, prevCount);
        toast.error(e instanceof Error ? e.message : 'Could not remove item.');
      }
    },
    [user, qc, cartKey, countKey, sync]
  );

  const clearAll = useCallback(async () => {
    if (!user) return;
    const prev = qc.getQueryData<CartItemRow[]>(cartKey);
    const prevCount = qc.getQueryData<number>(countKey);
    qc.setQueryData<CartItemRow[]>(cartKey, []);
    qc.setQueryData<number>(countKey, 0);
    try {
      await clearCartFn();
      sync();
    } catch (e) {
      if (prev !== undefined) qc.setQueryData(cartKey, prev);
      if (prevCount !== undefined) qc.setQueryData(countKey, prevCount);
      toast.error(e instanceof Error ? e.message : 'Could not clear cart.');
    }
  }, [user, qc, cartKey, countKey, sync]);

  return { setQuantity, removeItem, clearAll };
}
