import { describe, expect, it } from 'vitest';
import { buildAgentIntroMessage, cleanCsName, whatsappChatUrl } from '@/lib/customer-service';

describe('representative WhatsApp introduction', () => {
  it('renders the approved message with customer and agent names', () => {
    expect(buildAgentIntroMessage('Ada Obi', 'Grace')).toBe(
      'Hello Ada Obi,\n\nMy name is Grace, and I am your assigned Customer Service Representative at Zitro Market.\n\n' +
        "I'll be assisting you with your enquiries and making sure you have a smooth experience with our platform.\n\n" +
        'Please feel free to reach out whenever you need assistance.\n\nThank you for choosing Zitro Market!'
    );
  });
  it('falls back to "Hello there," without emitting null/undefined', () => {
    for (const c of [null, undefined, '', '   ', 'null', 'undefined']) {
      const m = buildAgentIntroMessage(c, 'Grace')!;
      expect(m.startsWith('Hello there,\n\n')).toBe(true);
      expect(m).not.toMatch(/undefined|null/);
    }
  });
  it('requires the representative identity', () => {
    expect(buildAgentIntroMessage('Ada', null)).toBeNull();
    expect(buildAgentIntroMessage('Ada', '   ')).toBeNull();
    expect(cleanCsName('  Grace   Eze ')).toBe('Grace Eze');
  });
  it('encodes the message into a normalized wa.me URL', () => {
    const m = buildAgentIntroMessage('Ada & Co', 'Grace')!;
    const url = whatsappChatUrl('+234 803 000 0000', m)!;
    expect(url.startsWith('https://wa.me/2348030000000?text=')).toBe(true);
    expect(decodeURIComponent(url.split('?text=')[1]!)).toBe(m);
    expect(url).toContain('%0A%0A');
    expect(whatsappChatUrl('0803 000 0000', m)).toBeNull();
  });
});

import { buildCsWhatsAppMessage, CS_AGENT_INTRO_KEY, CS_TEMPLATES } from '@/lib/customer-service';

describe('WhatsApp introduction invariant', () => {
  it('default option sends exactly the approved introduction', () => {
    expect(buildCsWhatsAppMessage('Ada', 'Grace', CS_AGENT_INTRO_KEY)).toBe(buildAgentIntroMessage('Ada', 'Grace'));
  });
  it('every existing template keeps the introduction first and drops its duplicate greeting', () => {
    const intro = buildAgentIntroMessage('Ada', 'Grace')!;
    for (const t of CS_TEMPLATES) {
      const m = buildCsWhatsAppMessage('Ada', 'Grace', t.key)!;
      expect(m.startsWith(intro + '\n\n')).toBe(true);
      expect(m.length).toBeGreaterThan(intro.length);
      expect(m.match(/Hello /g)).toHaveLength(1);
    }
  });
  it('no template produces a message without an agent identity', () => {
    for (const k of [CS_AGENT_INTRO_KEY, ...CS_TEMPLATES.map((t) => t.key)]) {
      expect(buildCsWhatsAppMessage('Ada', null, k)).toBeNull();
    }
  });
});

import { csIdentityQueryKey } from '@/lib/customer-service';

describe('representative identity cache', () => {
  it('partitions the cache by session user so a new sign-in never reuses a prior name', () => {
    expect(csIdentityQueryKey('user-a')).toEqual(['customer-service-identity', 'user-a']);
    expect(csIdentityQueryKey('user-a')).not.toEqual(csIdentityQueryKey('user-b'));
    expect(csIdentityQueryKey(undefined)).toEqual(['customer-service-identity', null]);
  });
});
