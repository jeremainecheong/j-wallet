import { expect, test } from "@playwright/test";
import { expectUsable } from "./support";

test("stolen money passes three checks and is stopped at the fourth", async ({ page }) => {
  await page.goto("/demo");
  await page.getByRole("link", { name: /The thief/ }).click();
  await page.getByRole("button", { name: /^Steal \$240/ }).click();
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(/^Noticed in \d+\.\d s\.$/, { timeout: 30_000 });
  await expect(page.getByText("0 of 60 points, let through")).toHaveCount(3);
  await expect(page.getByText("60 points, stopped")).toBeVisible();
  await expectUsable(page);
  await page.getByRole("link", { name: /How it works/ }).click();
  await expect(page.getByRole("heading", { name: "The thief every check lets through" })).toBeInViewport();
});

test("plays a recording, and says so, when no other can be started", async ({ page }) => {
  await page.route("**/demo/thief/chases", (route) => route.fulfill({ status: 429, json: { error: "visitor", wait: 30 } }));
  await page.goto("/demo/thief");
  await page.getByRole("button", { name: /^Steal \$240/ }).click();
  await expect(page.getByText(/This is a recording from \d+ \w+ \d{4}/)).toBeVisible();
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Noticed in 0.5 s.", { timeout: 15_000 });
});

test("another website cannot start one", async ({ request }) => {
  const response = await request.post("/demo/thief/chases", { headers: { origin: "https://example.com" } });
  expect(response.status()).toBe(403);
});
