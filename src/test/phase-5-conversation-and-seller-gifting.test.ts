import { describe, expect, it } from 'vitest';
import fs from 'node:fs';
import path from 'node:path';
import {
  generateGiftIdempotencyKey,
  mapSocialRpcError,
} from '@/lib/social';
import { describeCoinTransaction } from '@/lib/coins';

const readRepoFile = (relPath: string) =>
  fs.readFileSync(path.resolve(__dirname, '../..', relPath), 'utf8');

const migration0054Sql = readRepoFile('drizzle/migrations/0054_phase_5_listing_conversations_and_seller_gifting.sql');
const entryCardSrc = readRepoFile('src/components/ListingCommentsSection.tsx');
const roomSrc = readRepoFile('src/components/ListingConversationRoom.tsx');
const giftModalSrc = readRepoFile('src/components/CoinGiftModal.tsx');
const siteHeaderSrc = readRepoFile('src/components/SiteHeader.tsx');
const rootRouteSrc = readRepoFile('src/routes/__root.tsx');
const conversationRouteSrc = readRepoFile('src/routes/conversation.$entityType.$slug.tsx');
const productRouteSrc = readRepoFile('src/routes/p.$slug.tsx');
const serviceRouteSrc = readRepoFile('src/routes/service.$slug.tsx');
const moderationRouteSrc = readRepoFile('src/routes/admin.moderation.tsx');

describe('Phase 5 — Dedicated Listing Conversations & Direct Seller Coin Gifting', () => {
  describe('1. Migration 0054 Schema, Security & Financial Contracts', () => {
    it('extends coin_gifts for nullable comment_id and seller_listing consistency constraint', () => {
      expect(migration0054Sql).toContain('ALTER COLUMN comment_id DROP NOT NULL');
      expect(migration0054Sql).toContain(
        "CHECK (gift_context IN ('listing_comment', 'comment_reply', 'seller_listing'))"
      );
      expect(migration0054Sql).toContain('coin_gifts_context_comment_consistency');
      expect(migration0054Sql).toContain('idx_coin_gifts_entity_context');
    });

    it('enforces idempotency payload match, active wallets, server seller resolution, and double-entry ledger on gifting', () => {
      expect(migration0054Sql).toContain('CREATE OR REPLACE FUNCTION public.send_seller_coin_gift(');
      expect(migration0054Sql).toContain('REVOKE ALL ON FUNCTION public.send_seller_coin_gift(text, uuid, bigint, text, text) FROM PUBLIC, anon;');
      expect(migration0054Sql).toContain('GRANT EXECUTE ON FUNCTION public.send_seller_coin_gift(text, uuid, bigint, text, text) TO authenticated, service_role;');
      expect(migration0054Sql).toContain("RAISE EXCEPTION 'IDEMPOTENCY_MISMATCH:");
      expect(migration0054Sql).toContain("RAISE EXCEPTION 'SELF_GIFT_FORBIDDEN:");
      expect(migration0054Sql).toContain("RAISE EXCEPTION 'SENDER_WALLET_INACTIVE:");
      expect(migration0054Sql).toContain("RAISE EXCEPTION 'RECIPIENT_WALLET_INACTIVE:");
      expect(migration0054Sql).toContain('JOIN public.sellers s ON s.id = l.seller_id');
      expect(migration0054Sql).toContain('JOIN public.sellers s ON s.id = sv.seller_id');
      expect(migration0054Sql).toContain("'escrow_reserve'");
    });

    it('updates admin_reverse_coin_gift and deep-links notifications to /conversation/', () => {
      expect(migration0054Sql).toContain('IF v_gift.comment_id IS NOT NULL THEN');
      expect(migration0054Sql).toContain("'/conversation/' || p_entity_type || '/' || coalesce(v_listing_slug, '') || '?comment=' || v_comment.id::text");
      expect(migration0054Sql).toContain("'/conversation/' || p_entity_type || '/' || v_listing_slug");
      expect(migration0054Sql).toContain('seller_gifts_count');
      expect(migration0054Sql).toContain('comment_gifts_count');
    });

    it('does not leak private recipient balances or raw owner_id from get_listing_conversation_context', () => {
      const fnStart = migration0054Sql.indexOf('CREATE OR REPLACE FUNCTION public.get_listing_conversation_context');
      const fnEnd = migration0054Sql.indexOf('REVOKE ALL ON FUNCTION public.get_listing_conversation_context');
      const fnBody = migration0054Sql.slice(fnStart, fnEnd);
      const returnIdx = fnBody.lastIndexOf('RETURN jsonb_build_object(');
      const returnClause = fnBody.slice(returnIdx);
      expect(returnClause).not.toContain("'owner_id'");
      expect(returnClause).not.toContain("'seller_owner_id'");
      expect(returnClause).not.toContain("'recipient_user_id'");
      expect(returnClause).not.toContain("'user_id'");
      expect(returnClause).not.toContain("'balance'");
      expect(returnClause).not.toContain('wallet');
      expect(returnClause).toContain("'seller_gift_count'");
      expect(returnClause).toContain("'can_gift_seller'");
    });
  });

  describe('2. Social & Wallet Client Helpers', () => {
    it('maps Phase 5 and Phase 4 error codes accurately', () => {
      expect(mapSocialRpcError({ message: 'SELF_GIFT_FORBIDDEN: You cannot send a coin gift to yourself' }, 'Fallback')).toBe(
        'You cannot send a coin gift to yourself'
      );
      expect(mapSocialRpcError({ message: 'SELF_GIFT_FORBIDDEN: Own comment' }, 'Fallback')).toBe(
        'You cannot send a coin gift to your own comment.'
      );
      expect(mapSocialRpcError({ message: 'IDEMPOTENCY_MISMATCH: Different amount' }, 'Fallback')).toContain(
        'could not be reused'
      );
      expect(mapSocialRpcError({ message: 'RECIPIENT_WALLET_INACTIVE: Recipient wallet paused' }, 'Fallback')).toBe(
        'Recipient wallet paused'
      );
    });

    it('generates distinct prefixed idempotency keys for seller gifts vs comment gifts', () => {
      const id = 'abcdef12-0000-0000-0000-000000000099';
      const sellerKey = generateGiftIdempotencyKey(id, 'seller');
      const commentKey = generateGiftIdempotencyKey(id, 'gift');
      expect(sellerKey.startsWith('seller_abcdef12_')).toBe(true);
      expect(commentKey.startsWith('gift_abcdef12_')).toBe(true);
      expect(sellerKey).not.toBe(commentKey);
    });

    it('distinguishes seller gifts from comment gifts cleanly in Coin Wallet history', () => {
      const sellerSent = describeCoinTransaction({
        transaction_type: 'gift_sent',
        user_id: 'u1',
        beneficiary_user_id: null,
        reference: 'Seller Gift to Solidas Depot',
        metadata: {
          gift_context: 'seller_listing',
          recipient_display_name: 'Solidas Depot',
          note: 'Great service!',
        },
        status: 'completed',
      }, 'u1');
      expect(sellerSent.label).toBe('Gift Sent to Seller');
      expect(sellerSent.isCredit).toBe(false);
      expect(sellerSent.detail).toContain('To Solidas Depot');

      const sellerReceived = describeCoinTransaction({
        transaction_type: 'gift_received',
        user_id: 'u2',
        beneficiary_user_id: 'u2',
        reference: 'Seller Gift from Buyer One',
        metadata: {
          gift_context: 'seller_listing',
          sender_display_name: 'Buyer One',
        },
        status: 'completed',
      }, 'u2');
      expect(sellerReceived.label).toBe('Seller Gift Received');
      expect(sellerReceived.isCredit).toBe(true);
      expect(sellerReceived.detail).toContain('From Buyer One');

      const commentSent = describeCoinTransaction({
        transaction_type: 'gift_sent',
        user_id: 'u1',
        beneficiary_user_id: null,
        reference: 'Coin Gift to Ada',
        metadata: { gift_context: 'listing_comment', recipient_display_name: 'Ada' },
        status: 'completed',
      }, 'u1');
      expect(commentSent.label).toBe('Gift Sent to Commenter');
    });
  });

  describe('3. Dedicated Conversation UI, Compact Entry Card & Mobile Navigation Contracts', () => {
    it('replaces inline product/service comment streams with the compact conversation entry bar', () => {
      expect(entryCardSrc).toContain('Add comments or questions');
      expect(entryCardSrc).toContain('Open conversation and send a gift');
      expect(entryCardSrc).toContain('/conversation/$entityType/$slug');
      expect(entryCardSrc).not.toContain('handlePostComment');
      expect(entryCardSrc).not.toContain('<Textarea');
    });

    it('implements dedicated conversation room with seller gifting in the sticky bottom composer', () => {
      expect(roomSrc).toContain('aria-label="Gift seller Zitro Coins"');
      expect(roomSrc).toContain('onClick={openSellerGiftModal}');
      expect(roomSrc).toContain("mode: 'seller'");
      expect(roomSrc).toContain("mode: 'comment'");
      expect(roomSrc).toContain('100dvh');
      expect(roomSrc).toContain('overflow-y-auto');
      expect(roomSrc).toContain('env(safe-area-inset-bottom)');
      expect(roomSrc).toContain('Replying to');
    });

    it('forwards legacy ?comment= links from /p/$slug and /service/$slug into the conversation route', () => {
      expect(conversationRouteSrc).toContain("createFileRoute('/conversation/$entityType/$slug')");
      expect(conversationRouteSrc).toContain('getListingConversationFn');
      expect(productRouteSrc).toContain("entityType: 'product'");
      expect(productRouteSrc).toContain('/conversation/$entityType/$slug');
      expect(serviceRouteSrc).toContain("entityType: 'service'");
      expect(serviceRouteSrc).toContain('/conversation/$entityType/$slug');
    });

    it('hides global BottomNav and bottom padding on /conversation/ routes so mobile composer never collides', () => {
      expect(siteHeaderSrc).toContain("pathname.startsWith('/conversation/')");
      expect(rootRouteSrc).toContain('isConversationRoute');
    });

    it('supports seller_listing retry-safe key rotation in CoinGiftModal and Admin Moderation breakdown', () => {
      expect(giftModalSrc).toContain('sendSellerCoinGift');
      expect(giftModalSrc).toContain('setIdempotencyKey(makeFreshKey(resolvedTarget))');
      expect(moderationRouteSrc).toContain('Seller Gift');
      expect(moderationRouteSrc).toContain('Comment Gift');
      expect(moderationRouteSrc).toContain('seller_listing');
    });
  });
});
