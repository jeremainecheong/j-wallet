// A shop's day runs from its own midnight to the next, whatever the clocks do in between.
export function dayRange(now: Date, daysAgo: number): { from: number; to: number } {
  const midnight = (days: number) => new Date(now.getFullYear(), now.getMonth(), now.getDate() - daysAgo + days).getTime() / 1000;
  return { from: midnight(0), to: midnight(1) };
}

// The part of the day worth drawing: from the first sale to the last, never less than nine hours.
export function openHours(hours: number[], least = 9): { first: number; hours: number[] } {
  const sold = hours.flatMap((amount, hour) => (amount > 0 ? [hour] : []));
  let first = sold.length ? sold[0] : 9;
  let last = sold.length ? sold.at(-1)! : 17;
  while (last - first + 1 < Math.min(least, hours.length)) {
    if (last < hours.length - 1) last++;
    if (last - first + 1 < least && first > 0) first--;
  }
  return { first, hours: hours.slice(first, last + 1) };
}
