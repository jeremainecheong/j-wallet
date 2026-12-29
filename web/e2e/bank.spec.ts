import { expect, test } from "@playwright/test";
import { expectUsable, newEmail, signInAsBuyer } from "./support";

test("a buyer links a bank, tops up from it and lets it refill by itself", async ({ page }) => {
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("bank"));
  await page.getByRole("button", { name: "Top up", exact: true }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("button", { name: "Bank", exact: true }).click();
  await expect(dialog.getByRole("radiogroup", { name: "Your bank" })).toBeVisible();
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Agree and link" }).click();

  await dialog.getByLabel("Amount").fill("80");
  await expect(dialog.getByTestId("bank-split")).toContainText("Your bank takes a few days");
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Top up $80.00" }).click();
  await expect(dialog.getByTestId("bank-on-its-way")).toContainText("$80.00 is on its way");
  await dialog.getByRole("button", { name: "Done" }).click();

  // Nobody has checked who this is, so nothing can be spent before the bank pays.
  await expect(page.getByTestId("bank-incoming")).toContainText("Harbor Bank");
  await expect(page.getByTestId("wallet-balance")).toContainText("$0.00");
  await expectUsable(page);

  await page.goto("/wallet?view=cards");
  await expect(page.getByTestId("bank-account")).toContainText("Harbor Bank");
  await page.getByTestId("auto-top-up").click();
  await dialog.getByLabel("Add", { exact: true }).fill("40");
  await expectUsable(page);
  await dialog.getByRole("button", { name: /^Turn on/ }).click();
  await expect(page.getByTestId("auto-top-up")).toContainText("$40.00 when you have under $20.00");
  await expectUsable(page);
});
