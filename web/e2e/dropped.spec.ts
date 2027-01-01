import { expect, test, type Route } from "@playwright/test";
import { enterDemo, expectUsable, fillInCode, newEmail, signInAsBuyer } from "./support";

// Without the service worker, so that the test decides what arrives.
test.use({ serviceWorkers: "block" });

test("a part that does not load leaves the page standing, and can be asked for again", async ({ page }) => {
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("dropped"));
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.waitForLoadState("networkidle");

  await page.route("**/_next/static/**", (route) => route.abort());
  await page.getByRole("button", { name: "Receive", exact: true }).click();
  await expect(page.getByText("This did not open.")).toBeVisible();
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.getByRole("button", { name: "Account", exact: true }).click();
  await expect(page.getByText("This did not load.")).toBeVisible();

  await page.unroute("**/_next/static/**");
  await page.getByRole("button", { name: "Try again" }).click();
  await expect(page.getByRole("button", { name: "Sign out", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Home", exact: true }).click();
  await page.getByRole("button", { name: "Receive", exact: true }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
});

test("a form keeps what was typed when nobody answers, and is never sent again without a press", async ({ page, baseURL }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard");
  await page.getByRole("button", { name: "New order" }).first().click();
  const amount = page.getByLabel("Amount in US dollars");
  await amount.fill("25");
  const create = page.getByRole("button", { name: "Create order" });
  const everything = `${baseURL}/**`;
  let sent = 0;
  page.on("request", (request) => void (request.method() === "POST" && request.headers()["next-action"] && sent++));

  // Something answers that is not jwallet, then nobody does.
  for (const lose of [(route: Route) => route.fulfill({ status: 502, body: "Bad gateway" }), (route: Route) => route.abort("connectionreset")]) {
    await page.route(everything, lose);
    await create.click();
    await expect(page.getByText("Submitting again is safe; it will not happen twice.")).toBeVisible();
    await expect(amount).toHaveValue("25");
    await expectUsable(page);
    await page.unroute(everything);
  }
  expect(sent).toBe(2);
  await create.click();
  await expect(page.getByRole("heading", { name: "Order created" })).toBeVisible();
  expect(sent).toBe(3);
});

test("a page waits for the connection, and goes on by itself", async ({ page, baseURL }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard");
  await expect(page.getByRole("heading", { name: "Orders", exact: true })).toBeVisible();
  const everything = `${baseURL}/**`;
  await page.route(everything, (route) => route.abort("connectionreset"));
  await page.locator('tbody a[href^="/dashboard/orders/"]').first().click();
  const waiting = page.getByText("No connection. This page goes on by itself");
  await expect(waiting).toBeVisible();
  await page.unroute(everything);
  await expect(page.getByLabel("Order", { exact: true }).getByRole("heading", { level: 1 })).toBeVisible();
  await expect(waiting).toBeHidden();
});

test("the right code leads on without a word of warning", async ({ page }) => {
  await page.addInitScript(() => {
    const said: string[] = [];
    Object.assign(window, { said });
    new MutationObserver(() => {
      for (const alert of document.querySelectorAll("[role=alert]")) if (alert.textContent) said.push(alert.textContent);
    }).observe(document, { subtree: true, childList: true, characterData: true });
  });
  await page.goto("/sign-in");
  await page.locator("#team-email").fill("rowan@fern-and-field.example");
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/dashboard");
  await expect(page.getByRole("heading", { name: "Orders", exact: true })).toBeVisible();
  expect(await page.evaluate(() => (window as unknown as { said: string[] }).said)).toEqual([]);
});
