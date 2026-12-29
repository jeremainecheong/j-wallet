import { expect, test } from "@playwright/test";
import { expectUsable, fillInCode, newEmail } from "./support";

test("a shop sets up sales tax, and the till, the customer and the order agree on it", async ({ page, browser }, info) => {
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("tax"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await page.getByLabel("Your name").fill("Sam Reed");
  await page.getByLabel("Business name").fill("Reed Bakes");
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");

  const dialog = page.getByRole("dialog");
  await page.goto("/dashboard/settings");
  await page.getByRole("button", { name: "Add a rate" }).click();
  await dialog.getByLabel("Name").fill("Sales tax");
  await dialog.getByLabel("Percent").fill("lots");
  await dialog.getByRole("button", { name: "Add rate" }).click();
  await expect(dialog.getByText("Enter a percent up to 50, like 8.875.")).toBeVisible();
  await dialog.getByLabel("Percent").fill("8.875");
  await dialog.getByRole("button", { name: "Add rate" }).click();
  await expect(page.getByText("Usual rate", { exact: true }).first()).toBeVisible();
  await page.getByLabel("Tax number").fill("NY-123");
  await page.locator("#tax").getByRole("button", { name: "Save" }).click();
  await expect(page.getByText("Saved").last()).toBeVisible();
  await expectUsable(page);

  await page.goto("/till/items");
  await page.getByRole("button", { name: "Add item" }).click();
  await dialog.getByLabel("Name").fill("Bag of flour");
  await dialog.getByLabel("Price (USD)").fill("10");
  await dialog.getByLabel("Sales tax").click();
  await page.getByRole("option", { name: "No tax" }).click();
  await dialog.getByRole("button", { name: "Add item" }).click();
  await expect(page.locator("main li").filter({ hasText: "Bag of flour" })).toContainText(/no tax/i);
  await expectUsable(page);

  await page.goto("/till");
  await page.getByRole("button", { name: /Bag of flour/ }).click();
  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["2", "0", "00"]) await page.getByRole("button", { name: key, exact: true }).click();
  // $20.00 at 8.875% is $1.775.
  await expect(page.getByTestId("tax-added").filter({ visible: true })).toContainText("$1.78");
  await expectUsable(page);
  await page.getByRole("button", { name: "Charge $31.78" }).filter({ visible: true }).click();
  await expectUsable(page);

  const buyer = await (await browser.newContext(info.project.use)).newPage();
  await buyer.goto((await page.getByRole("link", { name: "Open the customer's page" }).getAttribute("href"))!);
  await expect(buyer.getByText("$1.78")).toBeVisible();
  await expectUsable(buyer);
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").first().click();
  await buyer.getByRole("button", { name: "Pay $31.78" }).click();
  await expect(buyer.getByRole("heading", { name: "Paid $31.78" })).toBeVisible();
  await expect(buyer.getByText("Sales tax 8.875%")).toBeVisible();
  await expect(buyer.getByText("NY-123")).toBeVisible();
  await expectUsable(buyer);
  await buyer.context().close();

  await page.goto("/till/sales");
  await page.getByRole("link", { name: /Bag of flour/ }).click();
  await expect(page.locator("main")).toContainText("Sales tax 8.875%$1.78");
  await expectUsable(page);

  await page.goto("/dashboard");
  await page.locator('main a[href^="/dashboard/orders/"]').filter({ visible: true }).first().click();
  await expect(page.getByText("What was sold")).toBeVisible();
  await expect(page.getByText("Includes Sales tax 8.875%")).toBeVisible();
  await expectUsable(page);
});
