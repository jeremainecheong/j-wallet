import { expect, test } from "@playwright/test";
import { expectUsable, newEmail, signInAsBuyer } from "./support";

test("a buyer plans the rent, changes it, skips, pauses and stops it", async ({ page, browser }, info) => {
  const friend = newEmail("landlord");
  const other = await browser.newContext(info.project.use);
  const theirs = await other.newPage();
  await theirs.goto("/wallet");
  await signInAsBuyer(theirs, friend);
  await expect(theirs.getByTestId("wallet-balance")).toBeVisible();
  await other.close();

  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("tenant"));
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await expect(page.getByTestId("coming-up")).toHaveCount(0);
  await page.goto("/wallet?view=planned");
  await page.getByRole("button", { name: "Plan a payment" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("First name").fill("Kim");
  await dialog.getByLabel("Last name").fill("Tan");
  await dialog.locator("button[type=submit]").click();
  await dialog.locator("#send-to").fill(friend);
  await dialog.locator("#send-amount").fill("450");
  await expect(dialog.getByText(/every month.* at 9 in the morning/i)).toBeVisible();
  await dialog.locator("#send-when-note").fill("Rent");
  await expectUsable(page);
  // An empty wallet may plan: the money only has to be there on the day.
  await dialog.getByRole("button", { name: "Plan $450.00" }).click();
  const row = page.getByTestId("planned").getByRole("button");
  await expect(row).toContainText("Rent");
  await expect(row).toContainText("$450.00");
  await expectUsable(page);

  await row.click();
  await dialog.locator("#planned-amount").fill("460");
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(row).toContainText("$460.00");
  await row.click();
  await dialog.getByRole("button", { name: "Skip next" }).click();
  await expect(row).not.toContainText("Today");
  await row.click();
  await dialog.getByRole("button", { name: "Pause" }).click();
  await expect(row).toContainText("Paused");
  await row.click();
  await dialog.getByRole("button", { name: "Resume" }).click();
  await expect(row).not.toContainText("Paused");

  await page.goto("/wallet");
  await expect(page.getByTestId("coming-up")).toContainText("Rent");
  await page.getByTestId("coming-up").click();
  await row.click();
  await dialog.getByRole("button", { name: "Stop", exact: true }).click();
  await dialog.getByRole("button", { name: "Stop it" }).click();
  await expect(page.getByText("Nothing planned")).toBeVisible();
});
