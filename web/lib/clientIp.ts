// The browser's address, for rate limits and the audit log. X-Forwarded-For
// can be sent by anyone, and each trusted proxy appends the address it saw, so
// only the entries our own proxies added count: WEB_PROXY_HOPS of them
// (default 1), read from the right.
export function clientIp(forwardedFor: string | null, hops = Number(process.env.WEB_PROXY_HOPS ?? "1")): string {
  const entries = (forwardedFor ?? "").split(",").map((entry) => entry.trim()).filter(Boolean);
  if (entries.length === 0) return "";
  const index = entries.length - (Number.isInteger(hops) && hops > 0 ? hops : 1);
  return entries[Math.max(index, 0)].slice(0, 64);
}
