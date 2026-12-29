import { readFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

test("a buyer finds old activity and keeps a month", async ({ page }) => {
  await enterDemo(page, "buyer");
  await page.goto("/wallet?view=activity");
  const found = page.getByRole("status").filter({ hasText: "found" });
  await page.getByLabel("Search your activity").fill("plum harbor");
  await expect(found).toContainText(/^\d+\+? found/);
  await page.getByLabel("When").selectOption("last-month");
  await expect(found).toContainText("found");
  await expectUsable(page);
  await page.getByLabel("Search your activity").fill("nothing is called this");
  await expect(page.getByText("Nothing matches")).toBeVisible();

  await page.getByRole("button", { name: "Statements" }).click();
  await expect(page.getByRole("heading", { name: "Statements" })).toBeVisible();
  await expectUsable(page);
  const month = page.getByTestId("statements").getByRole("listitem").nth(1);
  const [pdf] = await Promise.all([page.waitForEvent("download"), month.getByRole("button", { name: /^PDF/ }).click()]);
  expect(pdf.suggestedFilename()).toMatch(/^jwallet-\d{4}-\d\d\.pdf$/);
  expect((await readFile(await pdf.path())).subarray(0, 8).toString()).toBe("%PDF-1.4");
  const [sheet] = await Promise.all([page.waitForEvent("download"), month.getByRole("button", { name: /^Spreadsheet/ }).click()]);
  expect((await readFile(await sheet.path(), "utf8")).split("\r\n").length).toBeGreaterThan(5);
});
