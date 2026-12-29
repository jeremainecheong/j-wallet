import { expect, test, type Page } from "@playwright/test";
import { qrFor, qrSvg } from "../lib/qr";
import { expectUsable, newEmail, signInAsBuyer } from "./support";

// Opened from a home screen, as an iPhone reports it.
const installed = (page: Page) => page.addInitScript(() => Object.defineProperty(navigator, "standalone", { value: true }));

const ready = (page: Page) => page.evaluate(async () => void (await navigator.serviceWorker.ready));

async function walletWithMoney(page: Page) {
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("app"));
  await page.getByRole("button", { name: "Test funds", exact: true }).click();
  await page.locator("#fund-amount").fill("50");
  await page.getByRole("button", { name: /^Add \$/ }).click();
  await expect(page.getByTestId("wallet-balance")).toContainText("$50.00");
}

test("the app opens without a connection and never pretends a payment went through", async ({ page, context }) => {
  await installed(page);
  await walletWithMoney(page);
  await ready(page);

  // The line drops with the wallet open: it says so, and a transfer is refused before it leaves.
  await context.setOffline(true);
  await expect(page.getByText("You are offline. Nothing can be paid")).toBeVisible();
  await page.getByRole("button", { name: "Test funds", exact: true }).click();
  await page.locator("#fund-amount").fill("5");
  await page.getByRole("button", { name: /^Add \$/ }).click();
  await expect(page.getByRole("dialog")).toContainText("nothing was sent");
  await page.keyboard.press("Escape");

  // Opened again with no connection: the last balance, called that.
  await page.reload();
  await expect(page.getByTestId("last-known")).toContainText("$50.00");
  await expect(page.getByTestId("last-known")).toContainText("Last known balance");
  await expect(page.getByTestId("wallet-balance")).toHaveCount(0);
  await expectUsable(page);
  await page.goto("/checkout/0b6f3a8c-1d2e-4f50-9a1b-2c3d4e5f6a7b");
  await expect(page.getByRole("heading", { name: "You are offline" })).toBeVisible();

  // Back online the page loads itself again; let it, before going elsewhere.
  const again = page.waitForEvent("load");
  await context.setOffline(false);
  await again;
  await page.goto("/wallet");
  await expect(page.getByTestId("wallet-balance")).toContainText("$50.00");
});

test("a transfer whose answer was lost says it may have gone through, and cannot happen twice", async ({ page }) => {
  await walletWithMoney(page);
  await page.getByRole("button", { name: "Test funds", exact: true }).click();
  await page.locator("#fund-amount").fill("20");
  let lost = 0;
  await page.route("**/graphql", async (route) => {
    if (!route.request().postData()?.includes("addTestFunds") || lost > 0) return route.continue();
    lost += 1;
    await route.fetch(); // It reached jwallet; only the answer went missing.
    await route.abort();
  });
  await page.getByRole("button", { name: /^Add \$/ }).click();
  await expect(page.getByRole("dialog")).toContainText("may have gone through");
  await page.getByRole("button", { name: /^Add \$/ }).click();
  await expect(page.getByTestId("wallet-balance")).toContainText("$70.00");
});

test("the last balance shows while the new one is on its way, and leaves with the sign-in", async ({ page }) => {
  await installed(page);
  await walletWithMoney(page);
  let release = () => {};
  const held = new Promise<void>((resolve) => (release = resolve));
  await page.route("**/graphql", async (route) => {
    await held;
    await route.continue();
  });
  await page.reload();
  await expect(page.getByTestId("last-known")).toContainText("$50.00");
  release();
  await expect(page.getByTestId("wallet-balance")).toContainText("$50.00");
  await expect(page.getByTestId("last-known")).toHaveCount(0);

  await page.goto("/wallet?view=account");
  await page.getByRole("button", { name: "Sign out", exact: true }).click();
  await expect(page.locator("#sign-in-email")).toHaveValue("");
  const kept = await page.evaluate(() => Object.keys(localStorage).filter((key) => /balance|email|signedIn/i.test(key)));
  expect(kept).toEqual([]);
});

test("a browser tab keeps no balance", async ({ page }) => {
  await walletWithMoney(page);
  expect(await page.evaluate(() => localStorage.getItem("jwallet.lastBalance"))).toBeNull();
});

// A camera looking at whatever code window.scene holds.
const camera = (page: Page, codes: Record<string, string>) =>
  page.addInitScript((scenes) => {
    const canvas = document.createElement("canvas");
    canvas.width = 1280;
    canvas.height = 960;
    const paint = canvas.getContext("2d")!;
    const show = (name: string) => {
      const picture = new Image();
      picture.onload = () => setInterval(() => (window as { scene?: string }).scene === name && (paint.fillStyle = "#889", paint.fillRect(0, 0, 1280, 960), paint.drawImage(picture, 440, 280, 400, 400)), 50);
      picture.src = `data:image/svg+xml,${encodeURIComponent(scenes[name])}`;
    };
    Object.keys(scenes).forEach(show);
    (window as { scene?: string }).scene = Object.keys(scenes)[0];
    navigator.mediaDevices.getUserMedia = async () => canvas.captureStream(20);
  }, codes);

test("scanning a shop's code opens its page, and other codes are refused", async ({ page, baseURL }) => {
  const id = "0b6f3a8c-1d2e-4f50-9a1b-2c3d4e5f6a7b";
  await camera(page, { theirs: qrSvg(qrFor("https://evil.example/pay/abcdefgh23")), ours: qrSvg(qrFor(`${baseURL}/checkout/${id}`)) });
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("scan"));
  await page.getByRole("button", { name: "Scan", exact: true }).click();
  await expect(page.getByRole("dialog")).toContainText("not from jwallet");
  await expectUsable(page);
  expect(page.url()).not.toContain("evil");
  await page.evaluate(() => void ((window as { scene?: string }).scene = "ours"));
  await page.waitForURL(`**/checkout/${id}`);
});

test("without a camera the scanner still reads a picture", async ({ page, baseURL }) => {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      throw new DOMException("no", "NotAllowedError");
    };
  });
  await page.goto("/wallet?open=scan");
  await signInAsBuyer(page, newEmail("scan"));
  await expect(page.getByText("The camera is off for jwallet")).toBeVisible();
  const id = "0b6f3a8c-1d2e-4f50-9a1b-2c3d4e5f6a7b";
  const png = await page.evaluate(async (svg) => {
    const picture = new Image();
    picture.src = `data:image/svg+xml,${encodeURIComponent(svg)}`;
    await picture.decode();
    const canvas = Object.assign(document.createElement("canvas"), { width: 600, height: 600 });
    canvas.getContext("2d")!.drawImage(picture, 0, 0, 600, 600);
    return canvas.toDataURL("image/png").split(",")[1];
  }, qrSvg(qrFor(`${baseURL}/checkout/${id}`)));
  await page.locator("input[type=file]").setInputFiles({ name: "code.png", mimeType: "image/png", buffer: Buffer.from(png, "base64") });
  await page.waitForURL(`**/checkout/${id}`);
});
