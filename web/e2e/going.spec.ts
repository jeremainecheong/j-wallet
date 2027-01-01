import { expect, test, type Page } from "@playwright/test";
import { enterDemo } from "./support";

// What somebody sees between a press and the next page.
test.use({ serviceWorkers: "block" });

/** Holds the answer for the next page until it is let go. What is fetched ahead of a press comes as always. */
async function hold(page: Page, path: string) {
  let letGo = () => {};
  const gone = new Promise<void>((done) => (letGo = done));
  await page.route(
    (url) => url.pathname === path && url.searchParams.has("_rsc"),
    async (route) => {
      const headers = route.request().headers();
      if (!headers["next-router-prefetch"] && !headers["next-router-segment-prefetch"]) await gone;
      await route.continue();
    },
  );
  return letGo;
}

test("the menu lights up with the press, and grey boxes only stand in for a page that takes long", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard");
  const link = page.getByRole("navigation", { name: "Sections" }).getByRole("link", { name: /Links$/i });
  const box = page.locator("main [data-slot=skeleton]").filter({ visible: true });
  await expect(page.getByRole("heading", { name: "Orders", exact: true })).toBeVisible();
  await expect(box).toHaveCount(0);
  const letGo = await hold(page, "/dashboard/links");

  // Notes, for every picture the browser draws after the press, whether the menu is lit, and whether anything is grey.
  await link.evaluate((pressed) => {
    const seen = { lit: Infinity, grey: Infinity };
    Object.assign(window, { seen });
    pressed.addEventListener("click", () => {
      const from = performance.now();
      const look = () => {
        const now = performance.now() - from;
        if (pressed.getAttribute("aria-current")) seen.lit = Math.min(seen.lit, now);
        if ([...document.querySelectorAll("main [data-slot=skeleton]")].some((one) => one.checkVisibility())) seen.grey = Math.min(seen.grey, now);
        requestAnimationFrame(look);
      };
      look();
    });
  });
  await link.click();
  await expect(box.first()).toBeVisible();
  await expect(page.getByRole("heading", { name: "Payment links" })).toBeVisible();
  const { lit, grey } = await page.evaluate(() => (window as unknown as { seen: { lit: number; grey: number } }).seen);
  expect(lit).toBeLessThan(250);
  expect(grey).toBeGreaterThan(450);

  letGo();
  await expect(page.getByText("Collected from links")).toBeVisible();
  await expect(box).toHaveCount(0);
});

test("a view above a list lights up as it is pressed, and a search does not load the page again", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/invoices");
  const views = page.getByRole("navigation", { name: "Status" });
  await expect(views.locator("[aria-current]")).toHaveText("All");
  const letGo = await hold(page, "/dashboard/invoices");
  await views.getByRole("link", { name: "Paid", exact: true }).click();
  await expect(views.locator("[aria-current]")).toHaveText("Paid");
  expect(new URL(page.url()).search).toBe("");
  letGo();
  await page.waitForURL("**/invoices?status=paid");

  await page.evaluate(() => Object.assign(window, { same: true }));
  await page.getByLabel("Search invoices").fill("zzz");
  await page.getByLabel("Search invoices").press("Enter");
  await page.waitForURL(/q=zzz/);
  await expect(views.locator("[aria-current]")).toHaveText("Paid");
  expect(await page.evaluate(() => "same" in window)).toBe(true);
});

test("a page that looks again by itself asks for nothing but itself", async ({ page }) => {
  await page.clock.install();
  await page.goto("/status");
  await page.waitForLoadState("networkidle");
  const asked: string[] = [];
  page.on("request", (request) => {
    const url = new URL(request.url());
    if (request.method() === "POST" || url.searchParams.has("_rsc")) asked.push(`${request.method()} ${url.pathname}`);
  });
  const answer = page.waitForResponse((response) => response.request().method() === "POST");
  await page.clock.fastForward(60_000);
  await answer;
  await page.clock.runFor(2000); // the links of the page have had time to be fetched
  await page.waitForLoadState("networkidle");
  expect(asked).toEqual(["POST /status"]);
});

test("the figures of one day stay until those of the next are there, and make room after a moment", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.clock.install();
  await page.goto("/till/day");
  const taken = page.getByRole("region", { name: "Taken" });
  const boxes = page.locator("main [data-slot=skeleton]").filter({ visible: true });
  await expect(taken).toBeVisible();
  let letGo = () => {};
  const gone = new Promise<void>((done) => (letGo = done));
  await page.route(/\/day\?from=/, async (route) => {
    await gone;
    await route.continue();
  });

  await page.clock.pauseAt(Date.now() + 60_000);
  await page.getByRole("button", { name: "The day before" }).click();
  await expect(page.getByRole("heading", { name: "Yesterday" })).toBeVisible();
  await expect(taken).toBeVisible();
  await page.clock.runFor(600);
  await expect(taken).toHaveCount(0);
  await expect(boxes).toHaveCount(1);

  letGo();
  await expect(taken).toBeVisible();
});
