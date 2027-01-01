import { expect, test } from "@playwright/test";
import recording from "../lib/demo/tripRecording.json" with { type: "json" };
import { expectUsable } from "./support";

test("a first-time visitor presses Start and goes through all of it", async ({ page }) => {
  test.slow(); // five hundred real payments, and perhaps somebody else's first
  await page.goto("/demo");
  await expectUsable(page);
  await page.getByRole("link", { name: "Start the two-minute tour" }).click();
  const heading = page.getByRole("heading", { level: 1 });

  await expect(heading).toHaveText("Buy a packet of seeds.");
  await expectUsable(page);
  await page.getByRole("button", { name: "Pay $4.50" }).click();
  await expect(heading).toHaveText(/^Paid in [\d.]+ m?s\.$/, { timeout: 20_000 });
  await expect(page.getByRole("status")).toContainText("a receipt was written");
  await expectUsable(page);

  await page.getByRole("link", { name: /^Next/ }).click();
  await expect(heading).toHaveText("Now 500 at once.");
  await page.getByRole("button", { name: "Fire 500 payments" }).click();
  await expect(heading).toHaveText(/^\d+ paid\. Still \$1,200\.00\.$/, { timeout: 60_000 });
  await expectUsable(page);

  await page.getByRole("link", { name: /^Next/ }).click();
  await page.getByRole("button", { name: "Add one cent" }).click();
  await expect(heading).toHaveText("Caught by a cent.");
  await expectUsable(page);

  await page.getByRole("link", { name: /^Next/ }).click();
  await expect(page.getByText(/Replay of a real run/)).toBeVisible();
  await page.getByRole("button", { name: "Move it" }).click();
  await expect(heading).toHaveText("0 of 2,121 failed.");
  await expectUsable(page);

  await page.getByRole("link", { name: "Finish" }).click();
  await expect(heading).toContainText("keeps the money right");
  await expectUsable(page);
});

test("the tour says Paid as soon as the money has moved, and nobody waits for a server that does not answer", async ({ page }) => {
  let sent = 0;
  await page.route(/\/demo\/map\/trips/, (route) => {
    if (route.request().method() === "POST") return sent++ === 0 ? undefined : route.fulfill({ json: { id: "one" } });
    if (!route.request().url().includes("id=")) return route.fulfill({ json: null });
    // The money has moved, and the parts that come after it never say a word.
    return route.fulfill({ json: { ...recording, over: false, spans: recording.spans.filter(({ service }) => service === "core" || service === "edge-api"), marks: recording.marks.filter(({ kind }) => kind === "booked") } });
  });
  await page.goto("/demo/start/pay");
  const heading = page.getByRole("heading", { level: 1 });
  await page.getByRole("button", { name: "Pay $4.50" }).click();
  await expect(page.getByRole("status")).toContainText("Still paying");
  await expect(heading).toHaveText("The server needs a moment.");
  await expectUsable(page);
  await page.getByRole("button", { name: "Try again" }).click();
  await expect(heading).toHaveText(/^Paid in/, { timeout: 2_000 });
  await expect(page.getByRole("link", { name: /^Next/ })).toBeVisible();
});

test("a server that falls silent halfway through 500 payments does not hold anybody", async ({ page }) => {
  await page.goto("/demo/start/rush");
  const heading = page.getByRole("heading", { level: 1 });
  let silent = true;
  await page.route(/\/demo\/engine\/bursts/, (route) => {
    if (route.request().method() === "POST" && silent) return route.fulfill({ json: { id: "gone" } });
    if (!silent) return route.fulfill({ status: 503, json: { error: "unavailable" } });
  });
  await page.getByRole("button", { name: "Fire 500 payments" }).click();
  await expect(page.getByRole("button", { name: "Payments are running" })).toBeVisible();
  // While they run, there is a way on.
  await expect(page.getByRole("link", { name: "Skip this one" })).toBeVisible();
  await expect(heading).toHaveText("The server needs a moment.", { timeout: 20_000 });
  await expectUsable(page);
  silent = false;
  await page.getByRole("button", { name: "Try again" }).click();
  await expect(heading).toHaveText("The server needs a moment.");
  await expect(page.getByRole("button", { name: "Try again" })).toBeVisible();
});

test("the way can be left or skipped at any step", async ({ page }) => {
  await page.goto("/demo/start");
  await page.waitForURL("**/demo/start/pay");
  await page.getByRole("link", { name: "Skip this one" }).click();
  await page.waitForURL("**/demo/start/rush");
  await page.goBack();
  await page.waitForURL("**/demo/start/pay");
  await page.getByRole("link", { name: "Leave" }).click();
  await page.waitForURL("**/demo");
});

test("anyone can send a payment across the map and ask what a part is for", async ({ page }) => {
  await page.goto("/demo");
  await page.getByRole("link", { name: /Engineering marvels/ }).click();
  await expect(page.getByRole("heading", { level: 1 })).toContainText("What it takes to move $4.50");
  await page.getByText("From the balance", { exact: true }).click();
  await page.getByRole("button", { name: "Pay $4.50" }).click();
  await expect(page.getByText("Your payment", { exact: true })).toBeVisible({ timeout: 20_000 });
  await expect(page.getByRole("heading", { name: /^Paid in/ })).toBeVisible();
  await page.getByRole("button", { name: /^Core/ }).filter({ visible: true }).click();
  await expect(page.getByRole("region", { name: "Core" })).toContainText("Decides everything about money");
  await page.getByText("How we measured it: 4,494").click();
  await expect(page.getByText("make fuzz")).toBeVisible();
  await expectUsable(page);
});

test("another website cannot send a payment across the map", async ({ request }) => {
  const response = await request.post("/demo/map/trips", { headers: { origin: "https://example.com" }, data: { way: "card" } });
  expect(response.status()).toBe(403);
});

test.describe("with motion", () => {
  // Without the service worker, so that the test decides what is answered.
  test.use({ contextOptions: { reducedMotion: "no-preference" }, serviceWorkers: "block" });

  test("a press counts while the next page is still sliding in", async ({ page }) => {
    await page.route(/\/demo\/engine\/bursts/, (route) => route.fulfill({ status: 503, json: { error: "unavailable" } }));
    await page.goto("/demo/start/pay");
    await page.getByRole("button", { name: "Pay $4.50" }).click();
    const next = page.getByRole("link", { name: /^Next/ });
    await expect(next).toBeVisible({ timeout: 20_000 });
    await next.scrollIntoViewIfNeeded();
    const { x, y, width, height } = (await next.boundingBox())!;
    const press = () => page.mouse.click(x + width / 2, y + height / 2, { delay: 60 });
    await press();
    await page.waitForFunction(() => document.getAnimations().some(({ effect }) => (effect as KeyframeEffect).pseudoElement?.startsWith("::view-transition")));
    // The button to press lies where the last one did.
    await press();
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("The server needs a moment.");
  });
});
