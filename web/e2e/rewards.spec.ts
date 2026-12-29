import { expect, test, type Page } from "@playwright/test";
import { expectUsable, fillInCode, newEmail, signInAsBuyer } from "./support";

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
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("shop"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await page.getByLabel("Your name").fill("Sam Reed");
  await page.getByLabel("Business name").fill("Reed Bakes");
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");

  await test.step("the shop sets it up and sees what it costs", async () => {
    await page.goto("/dashboard/rewards");
    await expect(page.getByRole("heading", { name: "Set up your reward" })).toBeVisible();
    await expectUsable(page);
    await page.getByText("Money back").click();
    await page.getByText("10%", { exact: true }).click();
    await expect(page.getByTestId("reward-cost")).toContainText("You save in card fees");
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
    await expect(buyer.getByText("Paid. That was it.")).toBeVisible();
    await buyer.goto("/wallet");
    await expect(buyer.getByTestId("wallet-balance")).toContainText("$17.00");
    await expect(buyer.getByText("10% back to spend here")).toBeVisible();
    await expectUsable(buyer);
  });
  await other.close();

  await page.goto("/dashboard/rewards");
  await expect(page.getByTestId("repeat-sales")).toContainText("$13.00");
});
