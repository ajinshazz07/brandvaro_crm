const formatters = new Map<string, Intl.DateTimeFormat>();

function partsIn(timeZone: string, at: number) {
  let format = formatters.get(timeZone);
  if (!format) {
    format = new Intl.DateTimeFormat('en-US', {
      timeZone,
      hourCycle: 'h23',
      year: 'numeric',
      month: 'numeric',
      day: 'numeric',
      hour: 'numeric',
      minute: 'numeric',
      second: 'numeric',
    });
    formatters.set(timeZone, format);
  }
  const parts = Object.fromEntries(format.formatToParts(at).map((p) => [p.type, Number(p.value)]));
  return parts as Record<'year' | 'month' | 'day' | 'hour' | 'minute' | 'second', number>;
}

/** How far the zone's clock is ahead of UTC at that instant. */
function offset(timeZone: string, at: number) {
  const p = partsIn(timeZone, at);
  return Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) - Math.floor(at / 1000) * 1000;
}

/** When the clock in that zone shows midnight on that day. Twice, to settle daylight saving changes. */
function midnight(timeZone: string, year: number, month: number, day: number) {
  const wall = Date.UTC(year, month - 1, day);
  const first = wall - offset(timeZone, wall);
  return new Date(wall - offset(timeZone, first));
}

/** Start and end of "today" for a client, in its own time zone. */
export function dayBounds(timeZone: string, now = new Date()) {
  const p = partsIn(timeZone, now.getTime());
  return { start: midnight(timeZone, p.year, p.month, p.day), end: midnight(timeZone, p.year, p.month, p.day + 1) };
}
