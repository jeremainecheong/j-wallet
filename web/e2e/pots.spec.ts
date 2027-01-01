import { expect, test } from "@playwright/test";
import { expectUsable, newEmail, signInAsBuyer } from "./support";

test("a buyer sets money aside, takes some back and closes the pot", async ({ page }) => {
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("saver"));
  await page.getByRole("button", { name: "Test funds" }).click();
  await page.locator("#fund-amount").fill("80");
  await page.getByRole("button", { name: /^Add \$/ }).click();
  await expect(page.getByTestId("wallet-balance")).toContainText("$80.00");

  await page.getByTestId("pots-preview").click();
  await expectUsable(page);
  await page.getByTestId("new-pot").click();
  const dialog = page.getByRole("dialog");
  await dialog.locator("#pot-name").fill("New bike");
  await dialog.locator("#pot-goal").fill("40");
  await dialog.locator("#pot-first").fill("100");
  await dialog.locator("button[type=submit]").click();
  await expect(dialog.getByRole("alert")).toContainText("$80.00");
  await dialog.locator("#pot-first").fill("10");
  await dialog.locator("button[type=submit]").click();
  await expect(page.getByTestId("pot-balance")).toContainText("$10.00");
  await expectUsable(page);

  await page.getByRole("button", { name: "Put in" }).click();
  await dialog.getByRole("button", { name: "The rest, $30.00" }).click();
  await dialog.locator("button[type=submit]").click();
  await expect(page.getByTestId("pot-balance")).toContainText("$40.00");
  await expect(page.getByTestId("pot-moves").getByRole("listitem")).toHaveCount(2);

  await page.getByRole("button", { name: "Take out" }).click();
  await dialog.locator("#pot-amount").fill("5.50");
  await dialog.locator("button[type=submit]").click();
  await expect(page.getByTestId("pot-balance")).toContainText("$34.50");

  await page.getByRole("button", { name: "All pots" }).click();
  await expect(page.getByTestId("pots-total")).toContainText("$34.50");
  await page.getByTestId("round-ups").click();
  await dialog.getByRole("button", { name: "2 times" }).click();
  await dialog.getByRole("button", { name: "Turn on" }).click();
  await expect(page.getByTestId("round-ups")).toContainText("Your change goes to New bike");

  // Activity names the pot, and nothing was spent.
  await page.goto("/wallet?view=activity");
  await expect(page.getByText("New bike").first()).toBeVisible();
  await page.goto("/wallet?view=pots");
  await page.getByTestId("pots").getByRole("button", { name: "New bike" }).click();
  await page.getByRole("button", { name: "More for New bike" }).click();
  await page.getByRole("menuitem", { name: "Close this pot" }).click();
  await dialog.getByRole("button", { name: "Close pot" }).click();
  await expect(page.getByTestId("new-pot")).toBeVisible();
  await page.goto("/wallet");
  await expect(page.getByTestId("wallet-balance")).toContainText("$80.00");
});
