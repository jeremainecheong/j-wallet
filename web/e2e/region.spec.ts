import { expect, test } from "@playwright/test";
import { expectUsable } from "./support";

test("losing the region that leads stops payments for some seconds, and loses none", async ({ page }) => {
  await page.goto("/demo");
  await page.getByRole("link", { name: /The lost region/ }).click();
  await expect(page.getByText(/simulated on one machine/)).toBeVisible();
  await page.getByRole("button", { name: "Lose Singapore" }).click();
  await expect(page.getByText(/Singapore is gone, and nobody can pay/)).toBeVisible({ timeout: 10_000 });
  await expect(page.getByText(/Kuala Lumpur has taken over/)).toBeVisible({ timeout: 20_000 });
  await page.getByRole("button", { name: "Skip to the end" }).click();
  await expect(page.getByRole("heading", { level: 1 })).toHaveText(/^\d\.\d s, and nothing lost$/);
  await expect(page.getByText(/All 1,178 payments and transfers went through, each exactly once/)).toBeVisible();
  await expectUsable(page);
});

test("losing another one is not noticed", async ({ page }) => {
  await page.goto("/demo/region");
  for (const name of ["Kuala Lumpur", "Jakarta"]) {
    await page.getByRole("button", { name: `Lose ${name}` }).click();
    await page.getByRole("button", { name: "Skip to the end" }).click();
    await expect(page.getByRole("heading", { level: 1 })).toHaveText("Nobody noticed");
  }
  await page.getByRole("link", { name: /How it works/ }).click();
  await expect(page.getByRole("heading", { name: "Lose a whole region" })).toBeInViewport();
});
