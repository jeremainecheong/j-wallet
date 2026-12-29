// "Not now" on a suggestion, remembered on this device so it is not asked again for a while.
const KEY = (what: string) => `jwallet.later.${what}`;
const QUIET_FOR_MS = 60 * 24 * 60 * 60 * 1000;

export function putOff(what: string, now = Date.now()): void {
  window.localStorage.setItem(KEY(what), String(now));
}

export function isPutOff(what: string, now = Date.now()): boolean {
  const at = Number(window.localStorage.getItem(KEY(what)));
  return at > 0 && now - at < QUIET_FOR_MS;
}
