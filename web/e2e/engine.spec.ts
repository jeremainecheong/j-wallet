import { expect, test } from "@playwright/test";
import { expectUsable } from "./support";

test("anyone can fire a burst and watch the books come out right", async ({ page }) => {
  test.slow(); // up to 20 seconds of payments, and perhaps somebody else's burst first
  await page.goto("/demo");
  await page.getByRole("link", { name: /Fire 500 payments at once/ }).click();
  await expect(page.getByRole("heading", { level: 1 })).toContainText("The total holds");

  await page.getByText("100", { exact: true }).click();
  await page.getByText("Answers get lost", { exact: true }).click();
  const fire = page.getByRole("button", { name: "Fire 100 payments" });
  // One burst runs at a time, and the other browser's test may be first.
  await expect(async () => {
    await expect(fire).not.toHaveAttribute("aria-disabled", "true", { timeout: 30_000 });
    await fire.click();
    await expect(page.getByRole("status").filter({ hasText: /^Your burst/ })).toBeVisible({ timeout: 5_000 });
  }).toPass({ timeout: 90_000 });

  await expect(page.getByRole("status").filter({ hasText: "Your burst of 100" })).toContainText("All five checks came out right", { timeout: 40_000 });
  await expect(page.getByRole("heading", { name: "The books are right" })).toBeVisible();
  await expect(page.getByText("100 of 100 paid")).toBeVisible();
  await expectUsable(page);
});

test("another website cannot fire a burst", async ({ request }) => {
  const response = await request.post("/demo/engine/bursts", { headers: { origin: "https://example.com" }, data: { size: 100, trouble: "none" } });
  expect(response.status()).toBe(403);
});
