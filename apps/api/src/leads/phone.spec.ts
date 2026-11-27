import { normalizePhone } from './phone.js';

describe('normalizePhone', () => {
  it('accepts the usual ways of writing a number', () => {
    for (const input of ['+91 90000 00001', '9000000001', '09000000001', '0091-9000000001', '(+91) 90000-00001']) {
      expect(normalizePhone(input)).toBe('+919000000001');
    }
    expect(normalizePhone('+971 50 123 4567')).toBe('+971501234567');
  });

  it('rejects what is not a phone number', () => {
    for (const input of ['', '12345', 'abc', '+0123456789', '+91 90000 0000l']) expect(normalizePhone(input)).toBeNull();
  });
});
