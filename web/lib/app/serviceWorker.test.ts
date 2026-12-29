import { readFileSync } from "node:fs";
import { runInNewContext } from "node:vm";
import { beforeEach, describe, expect, it } from "vitest";

const HOME = "https://jwallet.example";
type Shown = { title: string; body: string; tag?: string; data: { url: string } };
type Window = { url: string; focused?: boolean };

// public/sw.js as the browser runs it, with a browser made of lists.
function worker(windows: Window[] = []) {
  const handlers: Record<string, (event: unknown) => void> = {};
  let shown: Shown[] = [];
  const seen = { opened: [] as string[], badge: 0 };
  const self = {
    addEventListener: (type: string, handler: (event: unknown) => void) => (handlers[type] = handler),
    location: new URL("/sw.js", HOME),
    navigator: { setAppBadge: async (count: number) => void (seen.badge = count) },
    clients: {
      matchAll: async () => windows.map((it) => ({ url: it.url, focus: () => (it.focused = true) })),
      openWindow: async (url: string) => void seen.opened.push(url),
    },
    registration: {
      showNotification: async (title: string, options: Omit<Shown, "title">) => {
        shown = [...shown.filter((it) => !it.tag || it.tag !== options.tag), { title, ...options }];
      },
      getNotifications: async () => shown,
    },
  };
  runInNewContext(readFileSync("public/sw.js", "utf8"), { self, URL });
  const fire = async (type: string, event: object) => {
    const waiting: Promise<unknown>[] = [];
    handlers[type]({ ...event, waitUntil: (work: Promise<unknown>) => waiting.push(work) });
    await Promise.all(waiting);
  };
  return {
    seen,
    shown: () => shown,
    push: (text?: string) => fire("push", { data: text === undefined ? null : { json: () => JSON.parse(text) } }),
    tap: (url: string) => fire("notificationclick", { notification: { data: { url }, close: () => {} } }),
  };
}

const sale = (title: string) =>
  JSON.stringify({ web_push: 8030, notification: { title, body: "Fern & Field", tag: "sales/1", navigate: `${HOME}/dashboard/orders/1` } });

describe("notifications in the service worker", () => {
  let browser: ReturnType<typeof worker>;
  beforeEach(() => (browser = worker()));

  it("show what was sent, the newest in place of the last with its tag", async () => {
    await browser.push(sale("New sale"));
    await browser.push(sale("New sale again"));
    expect(browser.shown()).toMatchObject([{ title: "New sale again", body: "Fern & Field", data: { url: `${HOME}/dashboard/orders/1` } }]);
    expect(browser.seen.badge).toBe(1);
  });

  it("always show something, or the browser takes the permission away", async () => {
    await browser.push("cut sho");
    await browser.push();
    expect(browser.shown().map((it) => it.title)).toEqual(["jwallet", "jwallet"]);
  });

  it("open what they are about, and only on our own site", async () => {
    await browser.tap(`${HOME}/requests/1`);
    await browser.tap("https://elsewhere.example/requests/1");
    expect(browser.seen.opened).toEqual([`${HOME}/requests/1`, HOME]);
  });

  it("use a window that shows it already, and leave any other alone", async () => {
    const paying = { url: `${HOME}/checkout/1` } as Window;
    const there = { url: `${HOME}/requests/1` } as Window;
    browser = worker([paying, there]);
    await browser.tap(there.url);
    expect([paying.focused, there.focused, browser.seen.opened]).toEqual([undefined, true, []]);
  });
});
