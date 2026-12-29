// Notifications on this device: asking the browser, and telling jwallet where to send them. One browser has one address
// for them, used by both the wallet and a shop's dashboard; jwallet keeps the two apart.
import { isInstalled, isIos } from "./platform";
import { toBytes, toText } from "../bytes";

export type PushPreference = { category: string; title: string; description: string; enabled: boolean };
// key: null where notifications are not offered, as in the shared demo.
export type PushSettings = { key: string | null; on: boolean; showDetails: boolean; preferences: PushPreference[] };
export type PushDevice = { endpoint: string; p256dh: string; auth: string; showDetails: boolean };

// How a wallet or a dashboard talks to jwallet about it. Each call throws with words for the person.
export type PushApi = {
  audience: "buyer" | "team";
  status: (endpoint: string | null) => Promise<PushSettings>;
  turnOn: (device: PushDevice) => Promise<PushSettings>;
  turnOff: (endpoint: string) => Promise<void>;
  choose: (category: string, enabled: boolean, endpoint: string | null) => Promise<PushSettings>;
};

// ready: it can be turned on here. install: an iPhone or iPad allows it only from the home screen. blocked: the person
// said no to the browser, and only its settings can change that. none: this browser cannot.
export type PushWay = "ready" | "install" | "blocked" | "none";

export function pushWay(): PushWay {
  if (!window.isSecureContext) return "none";
  if (!("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) {
    return isIos() && !isInstalled() ? "install" : "none";
  }
  return Notification.permission === "denied" ? "blocked" : "ready";
}

// What this device remembers: for whom it is on, what it shows, and when jwallet last heard of it.
type Kept = { who: string; endpoint: string; showDetails: boolean; at: number };
const KEY = (audience: PushApi["audience"]) => `jwallet.push.${audience}`;
const FRESH_FOR_MS = 24 * 60 * 60 * 1000;

function kept(audience: PushApi["audience"]): Kept | null {
  try {
    return JSON.parse(window.localStorage.getItem(KEY(audience)) ?? "null") as Kept | null;
  } catch {
    return null;
  }
}

export const isOnHere = (audience: PushApi["audience"], who: string) => kept(audience)?.who === who;

function keep(audience: PushApi["audience"], value: Kept | null) {
  if (value) window.localStorage.setItem(KEY(audience), JSON.stringify(value));
  else window.localStorage.removeItem(KEY(audience));
}

async function subscription(): Promise<PushSubscription | null> {
  if (pushWay() === "install" || pushWay() === "none") return null;
  const registration = await navigator.serviceWorker.getRegistration();
  return (await registration?.pushManager.getSubscription()) ?? null;
}

export async function pushStatus(api: PushApi, who: string): Promise<PushSettings> {
  const endpoint = (await subscription())?.endpoint ?? null;
  const settings = await api.status(endpoint);
  // Blocked since: jwallet still has the address, but nothing would show.
  const on = settings.on && pushWay() === "ready";
  keep(api.audience, on && endpoint ? { who, endpoint, showDetails: settings.showDetails, at: Date.now() } : null);
  return { ...settings, on };
}

// Asks the browser, which asks the person the first time. Call it from a tap: Safari refuses otherwise. Null when they
// said no or closed the question.
export async function turnOnPush(api: PushApi, who: string, key: string, showDetails: boolean): Promise<PushSettings | null> {
  if ((await Notification.requestPermission()) !== "granted") return null;
  const made = await subscribe(key);
  const settings = await api.turnOn({ ...described(made), showDetails });
  keep(api.audience, { who, endpoint: made.endpoint, showDetails, at: Date.now() });
  return settings;
}

async function subscribe(key: string): Promise<PushSubscription> {
  await navigator.serviceWorker.register("/sw.js", { updateViaCache: "none" });
  const { pushManager } = await navigator.serviceWorker.ready;
  const existing = await pushManager.getSubscription();
  if (existing) {
    const madeWith = existing.options.applicationServerKey;
    if (madeWith && toText(madeWith) === key) return existing;
    await existing.unsubscribe(); // Made for a key we no longer use: nothing we send would arrive.
  }
  return pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: toBytes(key) });
}

function described(made: PushSubscription) {
  const { keys } = made.toJSON();
  return { endpoint: made.endpoint, p256dh: keys?.p256dh ?? "", auth: keys?.auth ?? "" };
}

export async function turnOffPush(api: PushApi): Promise<void> {
  const made = await subscription();
  if (made) await api.turnOff(made.endpoint);
  keep(api.audience, null);
}

export async function choosePush(api: PushApi, category: string, enabled: boolean): Promise<PushSettings> {
  return api.choose(category, enabled, (await subscription())?.endpoint ?? null);
}

// Once a day, and for each new person, says that the device is still in use. jwallet then lets go of whoever had it on
// here before, and hears of an address the browser has changed.
export async function keepPushFresh(api: PushApi, who: string): Promise<void> {
  const made = await subscription();
  if (!made) return;
  const before = kept(api.audience);
  const same = before?.who === who && before.endpoint === made.endpoint;
  if (same && Date.now() - before.at < FRESH_FOR_MS) return;
  const settings = await pushStatus(api, who);
  if (!settings.on && before?.who === who && !same) {
    await api.turnOn({ ...described(made), showDetails: before.showDetails });
    keep(api.audience, { who, endpoint: made.endpoint, showDetails: before.showDetails, at: Date.now() });
  }
}

// On the way out: this device's address, so jwallet can forget it, after clearing what is on the screen. The browser
// drops the address as well, unless a shop's dashboard here still uses it. Never keeps anyone from signing out.
export async function leavePush(): Promise<string | null> {
  keep("buyer", null);
  const leaving = (async () => {
    const registration = await navigator.serviceWorker?.getRegistration();
    const shown = (await registration?.getNotifications?.()) ?? [];
    for (const it of shown) if (!isShop(it)) it.close();
    const made = await registration?.pushManager?.getSubscription();
    if (made && !kept("team")) await made.unsubscribe();
    return made?.endpoint ?? null;
  })().catch(() => null);
  return Promise.race([leaving, new Promise<null>((resolve) => setTimeout(resolve, 1500, null))]);
}

const isShop = ({ data }: Notification) => typeof data?.url === "string" && new URL(data.url, location.origin).pathname.startsWith("/dashboard");
