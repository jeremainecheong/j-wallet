import { expect, test } from "@playwright/test";
import { expectUsable } from "./support";

test("our ledger is done long before the database, and the page says what that means", async ({ page }) => {
  await page.goto("/demo");
  await page.getByRole("link", { name: /The race/ }).click();
  await expect(page.getByText(/recorded on a test machine on \d+ \w+ \d{4}/)).toBeVisible();
  await page.getByRole("button", { name: "Start the race" }).click();
  const [database, ours] = [page.getByRole("region", { name: "CockroachDB" }), page.getByRole("region", { name: "Our own ledger" })];
  await expect(ours.getByText(/^Done in/)).toBeVisible({ timeout: 10_000 });
  await expect(database.getByText(/^Done in/)).toBeHidden();
  await page.getByRole("button", { name: "Skip to the end" }).click();
  await expect(database.getByText("50,000")).toBeVisible();
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(/^\d+ times as quick$/);
  await expect(page.getByText(/jwallet itself would not become that much faster/)).toBeVisible();
  await expectUsable(page);
  await page.getByRole("link", { name: /How ours works/ }).click();
  await expect(page.getByRole("heading", { name: "A ledger that can do nothing else" })).toBeInViewport();
});
