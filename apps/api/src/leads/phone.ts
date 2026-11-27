/**
 * International format, e.g. +919000000001. A 10-digit number, or one starting
 * with 0, is taken as Indian: every client is in India for now.
 */
export function normalizePhone(input: string): string | null {
  const compact = input.replace(/[\s().-]/g, '');
  const withCode = /^\d{10}$/.test(compact)
    ? `+91${compact}`
    : /^0\d{10}$/.test(compact)
      ? `+91${compact.slice(1)}`
      : compact.startsWith('00')
        ? `+${compact.slice(2)}`
        : compact;
  return /^\+[1-9]\d{7,14}$/.test(withCode) ? withCode : null;
}
