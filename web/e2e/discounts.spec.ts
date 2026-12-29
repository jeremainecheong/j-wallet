import { expect, test, type Page } from "@playwright/test";
import { anotherPhone, expectUsable, newEmail, newShop, payByCard, signInAsBuyer } from "./support";

async function newCode(page: Page, code: string, fill: (dialog: ReturnType<Page["getByRole"]>) => Promise<void>) {
  await page.goto("/dashboard/discounts");
  await page.getByRole("button", { name: "New code" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Code", { exact: true }).fill(code);
  await fill(dialog);
  await dialog.getByRole("button", { name: "Start the code" }).click();
  await expect(page.getByTestId(`discount-${code.toUpperCase()}`)).toBeVisible();
}

async function type(buyer: Page, code: string) {
  await buyer.getByLabel("Code from the shop").fill(code);
  await buyer.getByRole("button", { name: "Apply" }).click();
}

async function newLink(page: Page, title: string, amount: string): Promise<string> {
  await page.goto("/dashboard/links");
  await page.getByRole("button", { name: "New link" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("What are you selling?").fill(title);
  await dialog.getByLabel("Amount (USD)").fill(amount);
  await dialog.getByRole("button", { name: "Create link" }).click();
  return (await dialog.getByRole("link", { name: "Preview" }).getAttribute("href"))!;
}

test("a shop makes a code, a stranger uses it on a payment link, and the shop sees what it did", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/dashboard/discounts");
  await expect(page.getByRole("heading", { name: "Fill a slow Tuesday" })).toBeVisible();
  await newCode(page, "spring20", async (dialog) => {
    await dialog.getByLabel("Percent off").fill("20");
    await dialog.getByLabel("Orders from (USD)").fill("10");
    await expect(dialog.getByTestId("discount-preview")).toContainText("SPRING20: 20% off");
    await expectUsable(page);
  });
  await newCode(page, "ONCE5", async (dialog) => {
    await dialog.getByText("An amount").click();
    await dialog.getByLabel("Amount off (USD)").fill("5");
    await dialog.getByLabel("Once per customer").click();
  });
  await expectUsable(page);
  const address = await newLink(page, "Bread class", "40");

  const buyer = await anotherPhone(browser, info);
  await buyer.goto(address);
  await buyer.getByRole("button", { name: "Add a code" }).click();
  await type(buyer, "nope");
  await expect(buyer.getByText("That code does not work here. Check it and try again.")).toBeVisible();
  await expectUsable(buyer);
  await type(buyer, "once5");
  await expect(buyer.getByText("That code works once per customer. Sign in to use it.")).toBeVisible();
  await expect(buyer.getByTestId("amount-due")).toHaveText("$40.00");
  await type(buyer, "spring20");
  await expect(buyer.getByTestId("amount-due")).toHaveText("$32.00");
  await expect(buyer.getByText("$40.00 less $8.00 with SPRING20")).toBeVisible();
  await expectUsable(buyer);

  await test.step("it comes off and goes back on, and a reload keeps it", async () => {
    await buyer.getByRole("button", { name: "Remove SPRING20" }).click();
    await expect(buyer.getByTestId("amount-due")).toHaveText("$40.00");
    await buyer.getByRole("button", { name: "Add a code" }).click();
    await type(buyer, "SPRING20");
    await expect(buyer.getByTestId("amount-due")).toHaveText("$32.00");
    await buyer.reload();
    await expect(buyer.getByTestId("amount-due")).toHaveText("$32.00");
  });
  await payByCard(buyer, "$32.00");
  await expect(buyer.getByText("Paid. That was it.")).toBeVisible();
  await expect(buyer.getByText("−$8.00")).toBeVisible();
  await expectUsable(buyer);

  await page.goto("/dashboard/discounts");
  await expect(page.getByTestId("discount-SPRING20")).toContainText("1 used");
  await expect(page.getByText("1 order, $8.00 taken off.")).toBeVisible();

  await test.step("someone with an account uses the other code once", async () => {
    await buyer.goto(address);
    await buyer.getByRole("button", { name: "Sign in instead" }).click();
    await signInAsBuyer(buyer, newEmail("code"));
    await buyer.getByRole("button", { name: "Add a code" }).click();
    await type(buyer, "ONCE5");
    await expect(buyer.getByTestId("amount-due")).toHaveText("$35.00");
    await payByCard(buyer, "$35.00");
    await expect(buyer.getByText("Paid. That was it.")).toBeVisible();
    await buyer.goto(address);
    await buyer.getByRole("button", { name: "Add a code" }).click();
    await type(buyer, "ONCE5");
    await expect(buyer.getByText("You have already used that code.")).toBeVisible();
  });

  await test.step("a code the shop stops is not charged to someone who still sees it", async () => {
    await type(buyer, "SPRING20");
    await expect(buyer.getByTestId("amount-due")).toHaveText("$32.00");
    await page.goto("/dashboard/discounts");
    await page.getByRole("button", { name: "Stop SPRING20" }).click();
    await page.getByRole("dialog").getByRole("button", { name: "Stop the code" }).click();
    await expect(page.getByTestId("discount-SPRING20")).toContainText("Ended");
    await buyer.getByRole("button", { name: "Pay $32.00" }).click();
    await expect(buyer.getByText("The discount code no longer works")).toBeVisible();
    await expect(buyer.getByTestId("amount-due")).toHaveText("$40.00");
    await expectUsable(buyer);
  });
  await buyer.context().close();
});

test("a code at the counter takes the discount off the sale and never off the tip", async ({ page, browser }, info) => {
  await newShop(page);
  await newCode(page, "HALF", async (dialog) => dialog.getByLabel("Percent off").fill("50"));
  await page.goto("/till/items");
  await page.getByRole("switch", { name: "Tips" }).click();
  await expect(page.getByText("Customers can add a tip")).toBeVisible();
  await page.goto("/till");
  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["2", "0", "0", "0"]) await page.getByRole("button", { name: key, exact: true }).click();
  await page.getByRole("button", { name: /^Charge/ }).filter({ visible: true }).click();
  const address = (await page.getByRole("link", { name: "Open the customer's page" }).getAttribute("href"))!;

  const buyer = await anotherPhone(browser, info);
  await buyer.goto(address);
  await buyer.getByRole("button", { name: "Add a code" }).click();
  await type(buyer, "half");
  await expect(buyer.getByTestId("sale-total")).toHaveText("$10.00");
  await buyer.getByRole("button", { name: /^20%/ }).click();
  await expect(buyer.getByTestId("sale-total")).toHaveText("$14.00");
  await expectUsable(buyer);
  await buyer.reload();
  await expect(buyer.getByTestId("sale-total")).toHaveText("$10.00");
  await buyer.getByRole("button", { name: /^20%/ }).click();
  await payByCard(buyer, "$14.00");
  await expect(buyer.getByRole("heading", { name: "Paid $14.00" })).toBeVisible();
  await expect(buyer.getByText("−$10.00")).toBeVisible();
  await expectUsable(buyer);
  await buyer.context().close();
  await expect(page.getByText("Includes a $4.00 tip.")).toBeVisible();

  await page.goto("/till/day");
  await expect(page.getByText("Taken off with codes, not in Taken")).toBeVisible();
  await expect(page.getByText("$14.00").first()).toBeVisible();
});
