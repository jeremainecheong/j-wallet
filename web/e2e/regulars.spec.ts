import { expect, test, type Browser, type BrowserContextOptions, type Page } from "@playwright/test";
import { expectUsable, fillInCode, newEmail, signInAsBuyer } from "./support";

async function openShop(page: Page, name: string) {
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("shop"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await page.getByLabel("Your name").fill("Sam Reed");
  await page.getByLabel("Business name").fill(name);
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");
}

async function sell(page: Page, what: string): Promise<string> {
  await page.goto("/dashboard/links");
  await page.getByRole("button", { name: "New link" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("What are you selling?").fill(what);
  await dialog.getByLabel("Amount (USD)").fill("5");
  await dialog.getByRole("button", { name: "Create link" }).click();
  return (await dialog.getByRole("link", { name: "Preview" }).getAttribute("href"))!;
}

async function customerWithMoney(browser: Browser, use: BrowserContextOptions, email: string): Promise<Page> {
  const buyer = await (await browser.newContext(use)).newPage();
  await buyer.goto("/wallet");
  await signInAsBuyer(buyer, email);
  await buyer.getByRole("button", { name: "Test funds" }).click();
  await buyer.locator("#fund-amount").fill("50");
  await buyer.getByRole("button", { name: /^Add \$/ }).click();
  await expect(buyer.getByTestId("wallet-balance")).toContainText("$50.00");
  return buyer;
}

async function pay(buyer: Page, link: string) {
  await buyer.goto(link);
  await buyer.getByRole("button", { name: "Pay $5.00" }).click();
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
}

test("a shop writes only to customers who agreed, until they stop it", async ({ page, browser }, info) => {
  test.setTimeout(120_000);
  const email = newEmail("regular");
  await openShop(page, "Reed Bakes");
  await page.goto("/dashboard/customers");
  await expectUsable(page);
  const link = await sell(page, "Rye");
  const buyer = await customerWithMoney(browser, info.project.use, email);
  const asked = buyer.getByTestId("hear-from-shop");

  await test.step("the customer is asked once, after paying", async () => {
    await pay(buyer, link);
    await expect(asked).toContainText("at most one a week");
    await expectUsable(buyer);
  });

  await test.step("until then the shop sees a visit and nobody's name", async () => {
    await page.goto("/dashboard/customers");
    await expect(page.locator("main")).toContainText("1 visit");
    await expect(page.locator("main")).not.toContainText(email);
  });

  await test.step("after a yes it can write", async () => {
    await asked.getByRole("button", { name: "Yes, please" }).click();
    await expect(asked).toContainText("Reed Bakes can now say hello");
    await expect(async () => {
      await page.goto("/dashboard/customers");
      await expect(page.locator("main")).toContainText("Agreed to hear from you");
      await page.locator('main li a[href^="/dashboard/customers/"]').first().click();
      await page.waitForURL(/customers\/[0-9a-f-]{36}$/);
      await expect(page.locator("main")).toContainText(email, { timeout: 3_000 });
    }).toPass();
    const bought = page.getByRole("region", { name: "What they bought" }).getByRole("row", { name: /Rye/ });
    await expect(bought).toContainText("$5.00");
    await expect(bought).toContainText("Paid");
    await expectUsable(page);
    await page.getByRole("link", { name: /^Write to/ }).click();
    await page.getByLabel("Title").fill("Rye is back");
    await page.getByLabel("Words").fill("We put one aside for you.");
    await expectUsable(page);
    await page.getByRole("button", { name: /^Send to/ }).click();
    await page.getByRole("dialog").getByRole("button", { name: "Send now" }).click();
    await expect(page.getByRole("region", { name: "Messages" }).getByText("Rye is back")).toBeVisible();
    await expect(page.getByText("They heard from you in the last 7 days")).toBeVisible();
  });

  await test.step("one tap in the email stops it, and can be undone", async () => {
    await buyer.goto(`/inbox?to=${encodeURIComponent(email)}`);
    await buyer.getByRole("button", { name: /Rye is back/ }).click();
    const stop = buyer.frameLocator("iframe").getByRole("link", { name: "Stop messages from Reed Bakes" });
    await buyer.goto((await stop.getAttribute("href"))!);
    await expect(buyer.getByRole("heading", { name: "No more messages from Reed Bakes" })).toBeVisible();
    await expectUsable(buyer);
    await buyer.getByRole("button", { name: "Undo" }).click();
    await expect(buyer.getByRole("heading", { name: "Reed Bakes can write to you again" })).toBeVisible();
  });

  await test.step("the wallet takes the name back too", async () => {
    await buyer.goto("/wallet?view=account#shops");
    const shops = buyer.getByTestId("shops");
    await expect(shops).toContainText("Can write to you");
    await expectUsable(buyer);
    await shops.getByRole("switch", { name: "Messages from Reed Bakes" }).click();
    await expect(shops).toContainText("Does not write to you");
    await shops.getByRole("button", { name: "Stop sharing my name and email" }).click();
    await expect(shops).toHaveCount(0);
    await page.reload();
    await expect(page.locator("main")).toContainText("Has not shared who they are");
    await expect(page.locator("main")).not.toContainText(email);
  });
  await buyer.context().close();
});

test("no thanks is kept", async ({ page, browser }, info) => {
  await openShop(page, "Reed Tea");
  const link = await sell(page, "Oolong");
  const buyer = await customerWithMoney(browser, info.project.use, newEmail("quiet"));
  const asked = buyer.getByTestId("hear-from-shop");
  await pay(buyer, link);
  await asked.getByRole("button", { name: "No thanks" }).click();
  await expect(asked).toHaveCount(0);
  const answered = buyer.waitForResponse(async (response) => response.url().endsWith("/graphql") && (response.request().postData() ?? "").includes("query ShopConsent"));
  await pay(buyer, link);
  await answered;
  await expect(asked).toHaveCount(0);
  await buyer.context().close();
});

test("a shop says hello after a first visit by itself, and stops", async ({ page }) => {
  await openShop(page, "Reed Buns");
  await page.goto("/dashboard/customers/messages");
  const moment = page.getByTestId("automatic-first");
  await expect(moment).toContainText("Off");
  await moment.getByRole("link", { name: "Write it" }).click();
  await expect(page.getByLabel("Title")).toHaveValue("It was good to meet you");
  await page.getByLabel("How many days after the first visit").fill("4");
  await expectUsable(page);
  await page.getByRole("button", { name: "Turn on" }).click();
  await expect(moment).toContainText("On");
  await moment.getByRole("link", { name: "Change" }).click();
  await expect(page.getByLabel("How many days after the first visit")).toHaveValue("4");
  await page.goto("/dashboard/customers/messages");
  await moment.getByRole("button", { name: "Turn off" }).click();
  await expect(moment).toContainText("Off");
});
