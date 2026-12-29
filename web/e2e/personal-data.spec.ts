import { readFile } from "node:fs/promises";
import { expect, test, type Page } from "@playwright/test";
import { expectUsable, newEmail, signInAsBuyer } from "./support";

async function enterCode(page: Page) {
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("button", { name: "Email me a code" }).click();
  const code = await dialog.getByTestId("dev-code").innerText();
  await dialog.getByLabel("Six-digit code").fill(code);
}

test("a buyer takes their data, asks to be deleted and thinks again", async ({ page }) => {
  const email = newEmail("leaver");
  await page.goto("/wallet?view=account");
  await signInAsBuyer(page, email);
  await page.getByRole("button", { name: /^Download your data/ }).click();
  await expectUsable(page);
  const download = page.waitForEvent("download");
  await enterCode(page);
  const file = JSON.parse(await readFile(await (await download).path(), "utf8"));
  expect(file.account.email).toBe(email);
  expect(file.payments).toEqual([]);
  await expect(page.getByRole("dialog")).toHaveCount(0);

  await page.getByRole("button", { name: /^Delete your account/ }).click();
  await enterCode(page);
  await expect(page.getByTestId("leaving")).toContainText("Your account will be deleted on");
  await expectUsable(page);
  await page.getByRole("button", { name: "Keep my account" }).click();
  await expect(page.getByTestId("leaving")).toHaveCount(0);
  await expect(page.getByRole("button", { name: /^Delete your account/ })).toBeVisible();
});

test("an account with money in it cannot be deleted yet", async ({ page }) => {
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("saver"));
  await page.getByRole("button", { name: "Test funds" }).click();
  await page.locator("#fund-amount").fill("5");
  await page.getByRole("button", { name: /^Add \$/ }).click();
  await expect(page.getByTestId("wallet-balance")).toContainText("$5.00");
  await page.goto("/wallet?view=account");
  await page.getByRole("button", { name: /^Delete your account/ }).click();
  await expect(page.getByRole("dialog")).toContainText("Not just yet");
  await expect(page.getByRole("dialog").getByRole("listitem")).toHaveCount(1);
  await expectUsable(page);
});
