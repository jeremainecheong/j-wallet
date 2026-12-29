import { expect, test } from "@playwright/test";
import { newEmail, signInAsBuyer } from "./support";

// Without the service worker, so that the test decides what arrives.
test.use({ serviceWorkers: "block" });

test("a part that does not load leaves the page standing, and can be asked for again", async ({ page }) => {
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("dropped"));
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.waitForLoadState("networkidle");

  await page.route("**/_next/static/**", (route) => route.abort());
  await page.getByRole("button", { name: "Receive", exact: true }).click();
  await expect(page.getByText("This did not open.")).toBeVisible();
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.getByRole("button", { name: "Account", exact: true }).click();
  await expect(page.getByText("This did not load.")).toBeVisible();

  await page.unroute("**/_next/static/**");
  await page.getByRole("button", { name: "Try again" }).click();
  await expect(page.getByRole("button", { name: "Sign out", exact: true })).toBeVisible();
  await page.getByRole("button", { name: "Home", exact: true }).click();
  await page.getByRole("button", { name: "Receive", exact: true }).click();
  await expect(page.getByRole("dialog")).toBeVisible();
});
