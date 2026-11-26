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
