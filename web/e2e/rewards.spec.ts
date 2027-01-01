import { expect, test, type Page } from "@playwright/test";
import { anotherPhone, expectUsable, newEmail, newShop, payByCard, signInAsBuyer } from "./support";

async function orderLink(page: Page, what: string, amount: string): Promise<string> {
  await page.goto("/dashboard");
  await page.getByRole("button", { name: "New order" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("What is it for?").fill(what);
  await dialog.getByLabel("Amount in US dollars").fill(amount);
  await dialog.getByRole("button", { name: "Create order" }).click();
  return dialog.locator("code").innerText();
}

async function paymentLink(page: Page, what: string, amount: string): Promise<string> {
  await page.goto("/dashboard/links");
  await page.getByRole("button", { name: "New link" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("What are you selling?").fill(what);
  await dialog.getByLabel("Amount (USD)").fill(amount);
  await dialog.getByRole("button", { name: "Create link" }).click();
  return (await dialog.getByRole("link", { name: "Preview" }).getAttribute("href"))!;
}

test("a shop gives money back and a regular spends it", async ({ page, browser }, info) => {
  await newShop(page);

  await test.step("the shop sets it up and sees what it costs", async () => {
    await page.goto("/dashboard/rewards");
    await expect(page.getByRole("heading", { name: "Set up your reward" })).toBeVisible();
    await expectUsable(page);
    await page.getByText("Money back").click();
    await page.getByText("10%", { exact: true }).click();
    await expect(page.getByTestId("reward-cost")).toContainText("When they pay by card");
    await page.getByRole("button", { name: "Start rewards" }).click();
    await expect(page.getByRole("heading", { name: "10% back to spend here" })).toBeVisible();
    await expectUsable(page);
  });
  const first = await orderLink(page, "Sourdough", "20");
  const second = await paymentLink(page, "Rye", "15");

  const other = await browser.newContext(info.project.use);
  const buyer = await other.newPage();
  await buyer.goto("/wallet");
  await signInAsBuyer(buyer, newEmail("regular"));
  await buyer.getByRole("button", { name: "Test funds" }).click();
  await buyer.locator("#fund-amount").fill("50");
  await buyer.getByRole("button", { name: /^Add \$/ }).click();
  await expect(buyer.getByTestId("wallet-balance")).toContainText("$50.00");

  await test.step("paying from the balance earns", async () => {
    await buyer.goto(first);
    await expect(buyer.getByTestId("checkout-reward")).toContainText("$2.00");
    await buyer.getByRole("button", { name: "Pay $20.00" }).click();
    await expect(buyer.getByTestId("reward-outcome")).toContainText("$2.00");
    await expectUsable(buyer);
  });

  await test.step("and the next visit costs less, from a payment link too", async () => {
    await buyer.goto(second);
    await expect(buyer.getByRole("switch", { name: "Use your reward" })).toBeChecked();
    await expectUsable(buyer);
    await buyer.getByRole("button", { name: "Pay $13.00" }).click();
    await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
    await buyer.goto("/wallet");
    await expect(buyer.getByTestId("wallet-balance")).toContainText("$17.00");
    await expect(buyer.getByText("10% back to spend here")).toBeVisible();
    await expectUsable(buyer);
  });
  await other.close();

  await page.goto("/dashboard/rewards");
  await expect(page.getByTestId("repeat-sales")).toContainText("$13.00");
});

test("someone pays by card, keeps what they earned, and it pays next time", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/dashboard/rewards");
  await page.getByText("Money back").click();
  await page.getByText("10%", { exact: true }).click();
  await page.getByRole("button", { name: "Start rewards" }).click();
  await expect(page.getByRole("heading", { name: "10% back to spend here" })).toBeVisible();
  const loaf = await paymentLink(page, "Sourdough", "20");
  const rye = await paymentLink(page, "Rye", "15");
  const roll = await paymentLink(page, "Roll", "1");

  const buyer = await anotherPhone(browser, info);
  const email = newEmail("first-timer");
  await test.step("without an account, in one step on the paid screen", async () => {
    await buyer.goto(loaf);
    await payByCard(buyer, "$20.00");
    const keep = buyer.getByTestId("keep-reward");
    await expect(keep).toContainText("$2.00");
    await expectUsable(buyer);
    await keep.getByLabel("Your email").fill(email);
    await keep.getByRole("button", { name: "Keep it" }).click();
    await expect(buyer.getByText("It is yours")).toBeVisible();
    await expectUsable(buyer);
  });

  await test.step("it is in the wallet, first thing", async () => {
    await buyer.goto("/wallet");
    await signInAsBuyer(buyer, email);
    await expect(buyer.getByTestId("shop-rewards")).toContainText("$2.00");
    // A tap lifts the shop's card out of the wallet.
    const card = buyer.getByTestId("shop-rewards").getByRole("button").first();
    await card.click({ position: { x: 90, y: 15 } });
    await expect(card).toHaveAttribute("aria-expanded", "true");
    await expect(buyer.getByText("$2.00 to spend here.")).toBeVisible();
    await expectUsable(buyer);
    await expectUsable(buyer);
  });

  await test.step("and takes money off a card payment", async () => {
    await buyer.goto(rye);
    await expect(buyer.getByRole("switch", { name: "Use your reward" })).toBeChecked();
    await payByCard(buyer, "$13.00");
    await expect(buyer.getByTestId("reward-outcome")).toContainText("$1.30");
    await expectUsable(buyer);
  });

  await test.step("until something is free", async () => {
    await buyer.goto(roll);
    await buyer.getByRole("button", { name: "Get it free" }).click();
    await expect(buyer.getByText("On us")).toBeVisible();
    await expectUsable(buyer);
  });
  await buyer.context().close();
});
