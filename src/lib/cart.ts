import { useQuery, useQueryClient } from '@tanstack/react-query';
import { useCallback, useMemo, useState } from 'react';
import { toast } from 'sonner';
import { useAuth } from '@/lib/auth';
import {
  addToCartFn,
  clearCartFn,
  getCartFn,
  getCartMembershipFn,
  removeCartItemFn,
  setCartQtyFn,
  type CartItemRow,
  type CartMembershipRow,
} from '@/lib/cart.functions';

export async function fetchUserCart(_userId: string): Promise<CartItemRow[]> {
  // Use one authenticated server-side read. A failed server request must surface
  // as an error instead of silently issuing a second, duplicate database query.
  const rows = await getCartFn();
  return Array.isArray(rows) ? rows : [];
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
  const membershipKey = ['cart-membership', user?.id ?? 'guest'];
  const { data: items = [] } = useQuery({
    queryKey: membershipKey,
    enabled: !!user?.id,
    staleTime: 15_000,
    queryFn: () => getCartMembershipFn(),
  });
  const [pending, setPending] = useState(false);

  const existing = listingId ? items.find((i) => i.listing_id === listingId) : undefined;
  const inCart = !!existing;
  const quantity = existing?.quantity ?? 0;

  const syncAllCartCaches = useCallback(() => {
    const userId = user?.id;
    if (!userId) return;
    // Keep invalidation scoped to this account and do not block the interaction
    // on background refetches. The server mutation is already committed.
    void qc.invalidateQueries({ queryKey: ['cart', userId] });
    void qc.invalidateQueries({ queryKey: ['cart-membership', userId] });
    void qc.invalidateQueries({ queryKey: ['cart-count', userId] });
  }, [qc, user?.id]);

  const addOrIncrement = useCallback(async () => {
    if (!listingId) return;
    if (!user) {
      toast.info('Sign in to add products to your cart.');
      return;
    }
    if (pending) return;
    setPending(true);
    const cartKey = ['cart', user.id];
    const membershipKey = ['cart-membership', user.id];
    const countKey = ['cart-count', user.id];
    const prevCart = qc.getQueryData<CartItemRow[]>(cartKey);
    const prevMembership = qc.getQueryData<CartMembershipRow[]>(membershipKey);
    const prevCount = qc.getQueryData<number>(countKey);

    // Cancel an in-flight membership read before applying the optimistic row;
    // otherwise its older empty response can overwrite the newly added item.
    await qc.cancelQueries({ queryKey: membershipKey, exact: true });
    const membershipBeforeWrite = qc.getQueryData<CartMembershipRow[]>(membershipKey);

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
    {
      const base = membershipBeforeWrite ?? [];
      const found = base.some((item) => item.listing_id === listingId);
      qc.setQueryData<CartMembershipRow[]>(
        membershipKey,
        found
          ? base.map((item) =>
              item.listing_id === listingId ? { ...item, quantity: Math.min(99, item.quantity + 1) } : item
            )
          : [...base, { listing_id: listingId, quantity: 1 }]
      );
    }
    if (!existing && typeof prevCount === 'number') {
      qc.setQueryData<number>(countKey, prevCount + 1);
    }

    try {
      // Avoid a blind browser-side retry after an ambiguous response: it can
      // increment the same item twice. The server mutation is atomic.
      const result = await addToCartFn({ data: { listingId } });
      if (result?.quantity) {
        qc.setQueryData<CartMembershipRow[]>(membershipKey, (current) => {
          const base = current ?? [];
          const found = base.some((item) => item.listing_id === listingId);
          return found
            ? base.map((item) =>
                item.listing_id === listingId ? { ...item, quantity: result.quantity } : item
              )
            : [...base, { listing_id: listingId, quantity: result.quantity }];
        });
        if (existing) {
          qc.setQueryData<CartItemRow[]>(cartKey, (current) =>
            current?.map((item) =>
              item.listing_id === listingId ? { ...item, quantity: result.quantity } : item
            )
          );
        }
      }
      toast.success(existing ? 'Updated quantity in your cart.' : 'Added to your cart.');
      syncAllCartCaches();
    } catch (e) {
      if (prevCart !== undefined) qc.setQueryData(cartKey, prevCart);
      if (membershipBeforeWrite !== undefined) qc.setQueryData(membershipKey, membershipBeforeWrite);
      else qc.removeQueries({ queryKey: membershipKey, exact: true });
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

  const sync = useCallback(() => {
    void qc.invalidateQueries({ queryKey: cartKey });
    void qc.invalidateQueries({ queryKey: countKey });
  }, [qc, cartKey, countKey]);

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
        await setCartQtyFn({ data: { itemId, quantity: qty } });
        sync();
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
        await removeCartItemFn({ data: { itemId } });
        sync();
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
      await clearCartFn();
      sync();
    } catch (e) {
      if (prev !== undefined) qc.setQueryData(cartKey, prev);
      toast.error(e instanceof Error ? e.message : 'Could not clear cart.');
    }
  }, [user, qc, cartKey, countKey, sync]);

  return { setQuantity, removeItem, clearAll };
}
