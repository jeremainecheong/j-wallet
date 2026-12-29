import { expect, test } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

test("a buyer looks at another month and sets a budget", async ({ page }) => {
  await enterDemo(page, "buyer");
  await page.goto("/wallet?view=spending");
  await expect(page.getByTestId("month-total")).toContainText("$");
  await expectUsable(page);
  await page.getByRole("region", { name: "By month" }).getByRole("button").nth(3).click();
  await expect(page.getByTestId("overall-budget")).toHaveCount(0);
  await page.getByRole("region", { name: "By month" }).getByRole("button").last().click();

  const budget = page.getByTestId("overall-budget");
  const dialog = page.getByRole("dialog");
  await budget.click();
  await dialog.locator("#budget-amount").fill("1234.50");
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(budget).toContainText("$1,234.50 a month");
  await budget.click();
  await dialog.getByRole("button", { name: "Remove" }).click();
  await expect(budget).toContainText("Set a monthly budget");
});
