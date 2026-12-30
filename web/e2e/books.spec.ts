import { readFile } from "node:fs/promises";
import { expect, type Page, test } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

const checked = async (page: Page) => {
  await page.getByRole("button", { name: "Check this payment" }).click();
  const dialog = page.getByRole("dialog").filter({ hasText: "It all fits" });
  await expect(dialog.getByText(/^Entr(y|ies) .* of [\d,]+\./)).toBeVisible();
  return dialog;
};

test("a buyer checks a payment on their own device and keeps the proof", async ({ page }) => {
  await enterDemo(page, "buyer");
  await page.goto("/wallet?view=activity");
  await page.getByRole("main").getByRole("button", { name: /Fern & Field/ }).first().click();
  const dialog = await checked(page);
  await expect(dialog.getByText(/First look from this device/)).toBeVisible();
  await expectUsable(page);

  const [file] = await Promise.all([page.waitForEvent("download"), dialog.getByRole("button", { name: "Save the proof" }).click()]);
  const proof = await readFile(await file.path(), "utf8");
  expect(JSON.parse(proof).format).toBe("jwallet-receipt-v1");
  expect(proof).not.toContain("Fern");

  await page.goto("/books");
  await expect(page.getByText(/entries this device saw before are still there, unchanged/)).toBeVisible();
});

test("a device that remembers another past says so and hands over what it saw", async ({ page }) => {
  await page.goto("/books");
  await expect(page.getByText(/First look from this device/)).toBeVisible();
  await page.evaluate(() => {
    const seen = JSON.parse(localStorage.getItem("jwallet.books.seen")!);
    localStorage.setItem("jwallet.books.seen", JSON.stringify({ ...seen, root: btoa("not what it was, 32 bytes long..") }));
  });
  await page.reload();
  await expect(page.getByText(/The record has changed/)).toBeVisible();
  await expect(page.getByRole("button", { name: "Save what this device remembers" })).toBeVisible();
});

test("a shop checks a sale", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard");
  await page.getByRole("button", { name: /^Paid/ }).click();
  await page.locator('main a[href^="/dashboard/orders/"]').filter({ visible: true }).first().click();
  await checked(page);
  await expectUsable(page);
});

test("anyone can try to cheat", async ({ page }) => {
  await page.goto("/books");
  await expect(page.getByText("Ana's phone agrees.")).toBeVisible();
  await page.getByRole("button", { name: "Let a new customer pay" }).click();
  await expect(page.getByText("Ana's phone is fine with that.")).toBeVisible();
  for (const cheat of ["Add one cent", "Make it disappear", "Swap it with the next"]) {
    await page.getByRole("button", { name: "Put it all back" }).click();
    await expect(page.getByText("Ana's phone agrees.")).toBeVisible();
    await page.getByRole("button", { name: cheat }).click();
    await expect(page.getByText("Ana's phone noticed.")).toBeVisible();
  }
  await expectUsable(page);
});
