import { dayBounds } from './time.js';

describe('dayBounds', () => {
  it("uses the client's day, not the server's", () => {
    // 01:30 on the 28th in India.
    const { start, end } = dayBounds('Asia/Kolkata', new Date('2026-11-27T20:00:00Z'));
    expect(start.toISOString()).toBe('2026-11-27T18:30:00.000Z');
    expect(end.toISOString()).toBe('2026-11-28T18:30:00.000Z');
  });

  it('handles a day shortened by daylight saving', () => {
    const { start, end } = dayBounds('America/New_York', new Date('2026-03-08T12:00:00Z'));
    expect(start.toISOString()).toBe('2026-03-08T05:00:00.000Z');
    expect(end.toISOString()).toBe('2026-03-09T04:00:00.000Z');
  });
});
