import { createECDH, randomBytes } from "node:crypto";
import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable, newEmail, signInAsBuyer } from "./support";

// A browser that says yes. Its push service is ours to invent, because a test browser has none behind it.
async function saysYes(page: Page) {
  const key = createECDH("prime256v1");
  key.generateKeys();
  const text = (bytes: Buffer) => bytes.toString("base64url");
  const device = { endpoint: `https://push.invalid/${randomBytes(12).toString("hex")}`, keys: { p256dh: text(key.getPublicKey()), auth: text(randomBytes(16)) } };
  await page.addInitScript((json) => {
    // Without a window a test browser refuses notifications whatever it is told.
    Object.defineProperty(Notification, "permission", { get: () => "granted" });
    Notification.requestPermission = async () => "granted";
    const here = () => window.localStorage.getItem("test.push") !== null;
    const subscription = { endpoint: json.endpoint, options: {}, toJSON: () => json, unsubscribe: async () => (window.localStorage.removeItem("test.push"), true) };
    const asKey = (bytes: Uint8Array) => ({ ...subscription, options: { applicationServerKey: bytes.buffer } });
    let made: Uint8Array | null = null;
    Object.assign(PushManager.prototype, {
      getSubscription: async () => (here() ? (made ? asKey(made) : subscription) : null),
      subscribe: async ({ applicationServerKey }: { applicationServerKey: Uint8Array }) => {
        window.localStorage.setItem("test.push", "1");
        made = applicationServerKey;
        return asKey(applicationServerKey);
      },
    });
  }, device);
  return device.endpoint;
}

const phone = (page: Page) => page.getByTestId("phone-notifications");
const choice = (page: Page, name: string) => page.getByTestId(`push-${name}`);

test("a buyer turns notifications on, chooses what about, and takes them along when signing out", async ({ page }) => {
  const endpoint = await saysYes(page);
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("push"));
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.goto("/wallet?view=account");
  await phone(page).getByRole("button", { name: "Turn on" }).click();
  await expect(phone(page)).toContainText("On for this device");

  // Private until asked: amounts and names are off, every kind is on.
  await expect(choice(page, "details")).not.toBeChecked();
  for (const kind of ["transfers", "requests", "refunds"]) await expect(choice(page, kind)).toBeChecked();
  const saved = () => page.waitForResponse((response) => response.url().endsWith("/graphql") && response.request().postData()!.includes("mutation"));
  await Promise.all([saved(), choice(page, "refunds").click()]);
  await Promise.all([saved(), choice(page, "details").click()]);
  await page.reload();
  await expect(choice(page, "refunds")).not.toBeChecked();
  await expect(choice(page, "details")).toBeChecked();
  await expectUsable(page);

  const [leaving] = await Promise.all([
    page.waitForRequest((request) => request.url().endsWith("/session") && request.method() === "DELETE"),
    page.getByRole("button", { name: "Sign out", exact: true }).click(),
  ]);
  expect(leaving.postDataJSON()).toEqual({ pushEndpoint: endpoint });
  expect(await page.evaluate(() => [localStorage.getItem("test.push"), localStorage.getItem("jwallet.push.buyer")])).toEqual([null, null]);
});

test("notifications left on by one person stop when another opens the app", async ({ page }) => {
  await saysYes(page);
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("first"));
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.goto("/wallet?view=account");
  await phone(page).getByRole("button", { name: "Turn on" }).click();
  await expect(phone(page)).toContainText("On for this device");

  // The session ends without a sign-out, and somebody else signs in.
  await page.context().clearCookies();
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("second"));
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.goto("/wallet?view=account");
  await expect(phone(page).getByRole("button", { name: "Turn on" })).toBeVisible();
});

test("someone waiting to be paid back is offered notifications, once", async ({ page }) => {
  await saysYes(page);
  await page.addInitScript(() => Object.defineProperty(navigator, "standalone", { value: true }));
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("asker"));
  await page.getByRole("button", { name: "Request", exact: true }).click();
  const ask = page.getByRole("dialog");
  await ask.getByLabel("First name").fill("Kim");
  await ask.getByLabel("Last name").fill("Tan");
  await ask.locator("button[type=submit]").click();
  await ask.locator("#request-amount").fill("12");
  await ask.locator("#request-people").fill(`${newEmail("friend")},`);
  await ask.getByRole("button", { name: "Ask for $12.00" }).click();
  await expect(page.getByTestId("asks")).toContainText("Waiting");
  const card = page.getByTestId("push-card");
  await expect(card).toContainText("Hear when they pay");
  await expectUsable(page);
  await card.getByRole("button", { name: "Not now" }).click();
  await expect(card).toHaveCount(0);
  await page.reload();
  await expect(page.getByTestId("asks")).toBeVisible();
  await expect(card).toHaveCount(0);
});

test("a shop's owner turns notifications on in Settings", async ({ page }) => {
  await saysYes(page);
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/settings");
  await phone(page).getByRole("button", { name: "Turn on" }).click();
  await expect(phone(page)).toContainText("On for this device");
  await expect(phone(page).getByRole("switch")).toHaveCount(4);
  await expectUsable(page);
  await phone(page).getByRole("button", { name: "Turn off" }).click();
  await expect(phone(page).getByRole("button", { name: "Turn on" })).toBeVisible();
});
