import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable, fillInCode, fromElsewhere, newEmail, signInAsBuyer } from "./support";

async function openShop(page: Page) {
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("shop"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await page.getByLabel("Your name").fill("Sam Reed");
  await page.getByLabel("Business name").fill("Reed Bakes");
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");
  await page.goto("/dashboard/subscriptions");
}

// Returns the address where people join.
async function openPlan(page: Page, { name, price, free }: { name: string; price: string; free?: string }) {
  await page.getByRole("button", { name: "New plan" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Name").fill(name);
  await dialog.getByLabel("Price (USD)").fill(price);
  if (free) await dialog.getByLabel("Free days first").fill(free);
  await dialog.getByRole("button", { name: "Create plan" }).click();
  await expect(dialog.getByRole("heading", { name: `${name} is open` })).toBeVisible();
  const address = await dialog.getByRole("link", { name: "Preview" }).getAttribute("href");
  await dialog.getByRole("button", { name: "Done" }).click();
  return address!;
}

test("a shop opens a plan, a customer joins with their balance, takes a break and leaves", async ({ page, browser }, info) => {
  await openShop(page);
  await expect(page.getByRole("heading", { name: "Money that comes back every month" })).toBeVisible();
  await expectUsable(page);

  await test.step("a mistake does not cost what was typed", async () => {
    await page.getByRole("button", { name: "New plan" }).first().click();
    const dialog = page.getByRole("dialog");
    await dialog.getByRole("button", { name: "Day pass" }).click();
    await dialog.getByLabel("Price (USD)").fill("abc");
    await expectUsable(page);
    await dialog.getByRole("button", { name: "Create plan" }).click();
    await expect(dialog.getByRole("alert")).toBeVisible();
    await expect(dialog.getByLabel("Name")).toHaveValue("Day pass");
    await page.keyboard.press("Escape");
  });
  await page.reload();
  const address = await openPlan(page, { name: "Bread club", price: "12" });

  const other = await browser.newContext(info.project.use);
  const buyer = await other.newPage();
  await buyer.goto(address);
  await expect(buyer.getByRole("heading", { level: 1 })).toContainText("Bread club");
  await expectUsable(buyer);
  await signInAsBuyer(buyer, newEmail("member"));
  await expect(buyer.getByRole("button", { name: "Join and pay $12.00" })).toBeVisible();
  await buyer.goto("/wallet");
  await buyer.getByRole("button", { name: "Test funds" }).click();
  await buyer.locator("#fund-amount").fill("30");
  await buyer.getByRole("button", { name: /^Add \$/ }).click();
  await expect(buyer.getByTestId("wallet-balance")).toContainText("$30.00");
  await buyer.goto(address);
  await expectUsable(buyer);
  await buyer.getByRole("button", { name: "Join and pay $12.00" }).click();
  await expect(buyer.getByRole("heading", { name: "You are in." })).toBeVisible();
  await expectUsable(buyer);
  await buyer.getByRole("link", { name: "See your subscription" }).click();
  await expect(buyer.getByTestId("subscription-payments").getByRole("listitem")).toHaveCount(1);
  await expectUsable(buyer);
  const mine = buyer.url();

  const dialog = buyer.getByRole("dialog");
  await buyer.getByRole("button", { name: "Pause", exact: true }).click();
  await dialog.getByText("2 months", { exact: true }).click();
  await expectUsable(buyer);
  await dialog.getByRole("button", { name: /^Pause from/ }).click();
  await buyer.getByRole("button", { name: "Do not pause" }).click();
  // The words above get shorter with the answer, and the buttons move up a line.
  await expect(buyer.getByRole("button", { name: "Pause", exact: true })).toBeVisible();
  await buyer.getByRole("button", { name: "End subscription" }).click();
  await dialog.getByRole("button", { name: "End it" }).click();
  await expect(buyer.getByRole("button", { name: "Keep it after all" })).toBeVisible();
  await expectUsable(buyer);

  await test.step("the wallet shows it, and joining twice is not possible", async () => {
    await buyer.goto("/wallet");
    await expect(buyer.getByTestId("wallet-balance")).toContainText("$18.00");
    await expect(buyer.getByRole("link", { name: /Bread club/ })).toHaveAttribute("href", new URL(mine).pathname);
    await buyer.goto(address);
    await expect(buyer.getByRole("heading", { name: "You already have this" })).toBeVisible();
  });
  await other.close();

  await page.reload();
  await page.getByRole("link", { name: "Bread club" }).click();
  await page.waitForURL("**/plans/*");
  await expect(page.getByText(/member-.*@example.com/).first()).toBeVisible();
  await expectUsable(page);
  await page.getByRole("link", { name: /member-/ }).first().click();
  await page.waitForURL("**/people/*");
  await expect(page.getByText("$12.00").first()).toBeVisible();
  await expectUsable(page);
});

test("a customer starts free days with a card, and the shop ends the plan", async ({ page, browser }, info) => {
  await openShop(page);
  const address = await openPlan(page, { name: "Book club", price: "22", free: "14" });

  const other = await browser.newContext(info.project.use);
  const buyer = await other.newPage();
  await buyer.goto(address);
  await signInAsBuyer(buyer, newEmail("reader"));
  await buyer.getByRole("radio", { name: /card/i }).click();
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").first().click();
  await buyer.getByRole("button", { name: "Start for free" }).click();
  await expect(buyer.getByRole("heading", { name: "You are in." })).toBeVisible();
  await buyer.getByRole("link", { name: "See your subscription" }).click();
  await expect(buyer.getByTestId("pays-with")).toContainText(/ending \d{4}/);
  await expect(buyer.getByTestId("subscription-payments")).toHaveCount(0);
  await expectUsable(buyer);

  await page.reload();
  await page.getByRole("link", { name: "Book club" }).click();
  await page.waitForURL("**/plans/*");
  await page.getByRole("button", { name: "End the plan" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "End the plan" }).click();
  await expect(page.getByRole("button", { name: "End the plan" })).toHaveCount(0);
  await expectUsable(page);
  await buyer.goto(address);
  await expect(buyer.getByText(/not taking new members|you already have this/i).first()).toBeVisible();
  await other.close();
});

test("a refused card does not cost the customer their place", async ({ page, browser }, info) => {
  await openShop(page);
  const address = await openPlan(page, { name: "Plant box", price: "34" });
  const other = await browser.newContext(info.project.use);
  await fromElsewhere(other);
  const buyer = await other.newPage();
  await buyer.goto(address);
  await signInAsBuyer(buyer, newEmail("grower"));
  const join = buyer.getByRole("button", { name: "Join and pay $34.00" });
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").filter({ hasText: /declin/i }).first().click();
  await join.click();
  await expect(buyer.getByRole("alert").first()).toContainText(/declined|refused|card/i);
  await expectUsable(buyer);
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").first().click();
  await join.click();
  await expect(buyer.getByRole("heading", { name: "You are in." })).toBeVisible();
  await other.close();
});

test("the demo's regular sees her subscriptions in her wallet", async ({ page }) => {
  await enterDemo(page, "buyer");
  await page.goto("/wallet");
  await expect(page.getByRole("link", { name: /Daily paper/ })).toBeVisible();
  await page.getByRole("link", { name: /Daily paper/ }).click();
  await expect(page.getByTestId("subscription-payments").getByRole("listitem").nth(2)).toBeVisible();
});

test("a member uses today's visit at the counter, and the till shows the same number", async ({ page, browser }, info) => {
  await openShop(page);
  await page.getByRole("button", { name: "New plan" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("button", { name: "Day pass" }).click();
  await expect(dialog.getByText("1 visit a day. Members press")).toBeVisible();
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Create plan" }).click();
  const address = await dialog.getByRole("link", { name: "Preview" }).getAttribute("href");
  await dialog.getByRole("button", { name: "Done" }).click();
  await page.goto("/till/passes");
  await expect(page.getByText("Waiting for the first one today")).toBeVisible();
  await expectUsable(page);

  const other = await browser.newContext(info.project.use);
  const buyer = await other.newPage();
  await buyer.goto(address!);
  await expect(buyer.getByText("1 visit a day")).toBeVisible();
  await signInAsBuyer(buyer, newEmail("regular"));
  await buyer.getByRole("radio", { name: /card/i }).click();
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").first().click();
  await buyer.getByRole("button", { name: "Start for free" }).click();
  await buyer.getByRole("link", { name: "See your subscription" }).click();
  await expect(buyer.getByTestId("uses-left")).toHaveText("1 visit left today");
  await expectUsable(buyer);
  const use = buyer.getByRole("button", { name: "Use today's visit" });
  await use.click();
  await expect(buyer.getByRole("heading", { name: "Are you at the counter?" })).toBeVisible();
  await expectUsable(buyer);
  await buyer.getByRole("dialog").getByRole("button", { name: "Use today's visit" }).click();
  const number = await buyer.getByTestId("use-number").innerText();
  await expectUsable(buyer);
  const clock = await buyer.getByTestId("live-clock").innerText();
  await expect(buyer.getByTestId("live-clock")).not.toHaveText(clock);

  const today = page.getByTestId("passes-today");
  await expect(today).toContainText(number);
  await expectUsable(page);
  await buyer.getByRole("button", { name: "Done" }).click();
  await expect(buyer.getByTestId("uses-left")).toHaveText("You had today's visit");
  await expect(use).toHaveCount(0);
  await expectUsable(buyer);

  await test.step("the shop gives it back, and hears of the next one while selling", async () => {
    await today.getByRole("button", { name: `Give back number ${number}` }).click();
    await expect(today).toContainText("Given back");
    // A use from before the till first looked is not announced.
    const looked = page.waitForResponse("**/till/api/passes");
    await page.goto("/till");
    await looked;
    await buyer.reload();
    await use.click();
    await buyer.getByRole("dialog").getByRole("button", { name: "Use today's visit" }).click();
    const next = await buyer.getByTestId("use-number").innerText();
    await expect(page.getByText(`1 visit, number ${next}`)).toBeVisible();
  });
  await other.close();

  await page.goto("/dashboard/subscriptions");
  await page.getByRole("link", { name: /regular-/ }).first().click();
  await page.waitForURL("**/people/*");
  await expect(page.getByTestId("member-uses").getByRole("listitem")).toHaveCount(2);
  await expect(page.getByText("No visits left today.")).toBeVisible();
  await expectUsable(page);
});

test("a customer moves up a plan and pays the difference, then plans to move down", async ({ page, browser }, info) => {
  await openShop(page);
  const address = await openPlan(page, { name: "Small box", price: "20" });
  await openPlan(page, { name: "Large box", price: "30" });
  await openPlan(page, { name: "Staff box", price: "1" });
  await test.step("the shop keeps one plan to those with its link", async () => {
    await page.reload();
    await page.getByRole("link", { name: "Staff box" }).click();
    await page.waitForURL("**/plans/*");
    await page.getByRole("button", { name: "Edit" }).click();
    const dialog = page.getByRole("dialog");
    await dialog.getByLabel("Members of your other plans can switch to it").uncheck();
    await expectUsable(page);
    await dialog.getByRole("button", { name: "Save" }).click();
    await expect(page.getByText("Joined by link only")).toBeVisible();
  });

  const other = await browser.newContext(info.project.use);
  const buyer = await other.newPage();
  await buyer.goto(address);
  await signInAsBuyer(buyer, newEmail("mover"));
  await expect(buyer.getByRole("button", { name: "Join and pay $20.00" })).toBeVisible();
  await buyer.goto("/wallet");
  await buyer.getByRole("button", { name: "Test funds" }).click();
  await buyer.locator("#fund-amount").fill("50");
  await buyer.getByRole("button", { name: /^Add \$/ }).click();
  await expect(buyer.getByTestId("wallet-balance")).toContainText("$50.00");
  await buyer.goto(address);
  await buyer.getByRole("button", { name: "Join and pay $20.00" }).click();
  await buyer.getByRole("link", { name: "See your subscription" }).click();

  const dialog = buyer.getByRole("dialog");
  const standing = buyer.getByTestId("subscription-standing");
  await buyer.getByRole("button", { name: "Switch plan" }).click();
  await expect(dialog.getByText("Large box").first()).toBeVisible();
  await expect(dialog.getByText("Staff box")).toHaveCount(0);
  await expect(dialog.getByTestId("switch-sum")).toContainText("−$20.00");
  await expectUsable(buyer);
  await dialog.getByRole("button", { name: "Switch and pay $10.00" }).click();
  await expect(standing).toContainText("for $30.00");
  await expect(buyer.getByTestId("subscription-payments").getByRole("listitem").first()).toContainText("after $20.00 off");
  await expectUsable(buyer);

  await buyer.getByRole("button", { name: "Switch plan" }).click();
  await expect(dialog.getByTestId("switch-terms")).toContainText("Nothing to pay today. You keep Large box until");
  await expectUsable(buyer);
  await dialog.getByRole("button", { name: /^Switch on / }).click();
  await expect(standing).toContainText("Then Small box begins, at $20.00 a month");
  await expectUsable(buyer);
  await buyer.getByRole("button", { name: "Stay on Large box" }).click();
  await expect(standing).toContainText("for $30.00");
  await buyer.goto("/wallet");
  await expect(buyer.getByTestId("wallet-balance")).toContainText("$20.00");
  await other.close();

  await page.goto("/dashboard/subscriptions");
  await page.getByRole("link", { name: "Large box" }).click();
  await page.waitForURL("**/plans/*");
  await page.getByRole("link", { name: /mover-/ }).first().click();
  await page.waitForURL("**/people/*");
  await expect(page.getByText("after $20.00 off for switching")).toBeVisible();
  await expectUsable(page);
});
