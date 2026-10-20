import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useCallback, useMemo, useState } from 'react';
import { toast } from 'sonner';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/lib/auth';
import {
  addToCartFn,
  clearCartFn,
  CART_SELECT,
  getCartFn,
  mapCartItemRow,
  removeCartItemFn,
  setCartQtyFn,
  type CartItemRow,
} from '@/lib/cart.functions';

export async function fetchUserCart(userId: string): Promise<CartItemRow[]> {
  try {
    const rows = await getCartFn();
    if (Array.isArray(rows)) return rows;
  } catch {
    // Fallback to direct authenticated browser client query (guarded by owner RLS)
  }
  const { data, error } = await supabase
    .from('cart_items')
    .select(CART_SELECT)
    .eq('user_id', userId)
    .order('created_at');
  if (error) throw new Error(error.message);
  return (data ?? []).map(mapCartItemRow);
}

export function useCartItems() {
  const { user } = useAuth();
  return useQuery({
    queryKey: ['cart', user?.id ?? 'guest'],
    enabled: !!user?.id,
    staleTime: 15_000,
    queryFn: () => fetchUserCart(user!.id),
  });
}

export function useCartMembership(listingId: string | undefined) {
  const { user } = useAuth();
  const qc = useQueryClient();
  const { data: items = [] } = useCartItems();
  const [pending, setPending] = useState(false);

  const existing = listingId ? items.find((i) => i.listing_id === listingId) : undefined;
  const inCart = !!existing;
  const quantity = existing?.quantity ?? 0;

  const syncAllCartCaches = useCallback(async () => {
    await Promise.all([
      qc.invalidateQueries({ queryKey: ['cart'] }),
      qc.invalidateQueries({ queryKey: ['cart-count'] }),
    ]);
  }, [qc]);

  const addOrIncrement = useCallback(async () => {
    if (!listingId) return;
    if (!user) {
      toast.info('Sign in to add products to your cart.');
      return;
    }
    if (pending) return;
    setPending(true);
    const cartKey = ['cart', user.id];
    const countKey = ['cart-count', user.id];
    const prevCart = qc.getQueryData<CartItemRow[]>(cartKey);
    const prevCount = qc.getQueryData<number>(countKey);

    // Optimistic update
    if (prevCart) {
      const found = prevCart.find((x) => x.listing_id === listingId);
      if (found) {
        qc.setQueryData<CartItemRow[]>(
          cartKey,
          prevCart.map((x) => (x.listing_id === listingId ? { ...x, quantity: Math.min(99, x.quantity + 1) } : x))
        );
      }
    }
    if (!existing && typeof prevCount === 'number') {
      qc.setQueryData<number>(countKey, prevCount + 1);
    }

    try {
      try {
        await addToCartFn({ data: { listingId } });
      } catch {
        // Direct RLS fallback
        const { data: cur } = await supabase
          .from('cart_items')
          .select('id,quantity')
          .eq('user_id', user.id)
          .eq('listing_id', listingId)
          .maybeSingle();
        if (cur) {
          const { error } = await supabase
            .from('cart_items')
            .update({ quantity: Math.min(99, Number(cur.quantity) + 1) })
            .eq('id', cur.id);
          if (error) throw error;
        } else {
          const { error } = await supabase
            .from('cart_items')
            .insert({ user_id: user.id, listing_id: listingId, quantity: 1 });
          if (error) throw error;
        }
      }
      toast.success(existing ? 'Updated quantity in your cart.' : 'Added to your cart.');
      await syncAllCartCaches();
    } catch (e) {
      if (prevCart !== undefined) qc.setQueryData(cartKey, prevCart);
      if (prevCount !== undefined) qc.setQueryData(countKey, prevCount);
      toast.error(e instanceof Error ? e.message : 'Could not add to cart. Please try again.');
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

  const sync = useCallback(async () => {
    await Promise.all([
      qc.invalidateQueries({ queryKey: ['cart'] }),
      qc.invalidateQueries({ queryKey: ['cart-count'] }),
    ]);
  }, [qc]);

  const setQuantity = useCallback(
    async (itemId: string, nextQty: number) => {
      if (!user) return;
      const qty = Math.floor(nextQty);
      const prev = qc.getQueryData<CartItemRow[]>(cartKey);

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
        try {
          await setCartQtyFn({ data: { itemId, quantity: qty } });
        } catch {
          if (qty <= 0) {
            const { error } = await supabase.from('cart_items').delete().eq('id', itemId).eq('user_id', user.id);
            if (error) throw error;
          } else {
            const { error } = await supabase
              .from('cart_items')
              .update({ quantity: Math.min(qty, 99) })
              .eq('id', itemId)
              .eq('user_id', user.id);
            if (error) throw error;
          }
        }
        await sync();
      } catch (e) {
        if (prev !== undefined) qc.setQueryData(cartKey, prev);
        toast.error(e instanceof Error ? e.message : 'Could not update quantity.');
      }
    },
    [user, qc, cartKey, countKey, sync]
  );

  const removeItem = useCallback(
    async (itemId: string) => {
      if (!user) return;
      const prev = qc.getQueryData<CartItemRow[]>(cartKey);
      if (prev) {
        const next = prev.filter((x) => x.item_id !== itemId);
        qc.setQueryData<CartItemRow[]>(cartKey, next);
        qc.setQueryData<number>(countKey, next.length);
      }
      try {
        try {
          await removeCartItemFn({ data: { itemId } });
        } catch {
          const { error } = await supabase.from('cart_items').delete().eq('id', itemId).eq('user_id', user.id);
          if (error) throw error;
        }
        await sync();
      } catch (e) {
        if (prev !== undefined) qc.setQueryData(cartKey, prev);
        toast.error(e instanceof Error ? e.message : 'Could not remove item.');
      }
    },
    [user, qc, cartKey, countKey, sync]
  );

  const clearAll = useCallback(async () => {
    if (!user) return;
    const prev = qc.getQueryData<CartItemRow[]>(cartKey);
    qc.setQueryData<CartItemRow[]>(cartKey, []);
    qc.setQueryData<number>(countKey, 0);
    try {
      try {
        await clearCartFn();
      } catch {
        const { error } = await supabase.from('cart_items').delete().eq('user_id', user.id);
        if (error) throw error;
      }
      await sync();
    } catch (e) {
      if (prev !== undefined) qc.setQueryData(cartKey, prev);
      toast.error(e instanceof Error ? e.message : 'Could not clear cart.');
    }
  }, [user, qc, cartKey, countKey, sync]);

  return { setQuantity, removeItem, clearAll };
}
