import { expect, test } from "@playwright/test";
import { enterDemo, newShop } from "./support";

test("a shop chooses how careful the checks are", async ({ page }) => {
  await newShop(page);
  await page.goto("/dashboard/protection");
  await expect(page.getByText("No payments to check yet")).toBeVisible();
  await page.getByText("Strict", { exact: true }).click();
  await page.getByLabel("Ask for a sign-in on large card payments").click();
  await page.getByLabel("Above (USD)").fill("75");
  await page.getByRole("button", { name: "Save" }).click();
  await expect(page.getByText("Saved. It counts from the next payment.")).toBeVisible();
  await page.reload();
  await expect(page.getByLabel("Strict")).toBeChecked();
  await expect(page.getByLabel("Above (USD)")).toHaveValue("75.00");
});

test("staff try a rule on the past before switching it on", async ({ page }, info) => {
  const name = `Test rule ${info.project.name} ${Date.now()}`;
  await enterDemo(page, "operator");
  await page.goto("/risk/rules");
  await page.getByRole("button", { name: "New rule" }).click();
  await page.getByLabel("Name").fill(name);
  await page.getByLabel("Do this").selectOption("Let it through");
  await page.getByRole("textbox", { name: "Amount" }).fill("9000");
  await expect(page.getByRole("button", { name: "Switch it on" })).toHaveCount(0);
  await page.getByRole("button", { name: "Try it on the last 30 days" }).click();
  await expect(page.getByTestId("rule-trial")).toContainText("It fits");
  await page.getByRole("button", { name: "Switch it on" }).click();
  await expect(page.getByText("The rule is on")).toBeVisible();
  await page.getByRole("button", { name: `Remove ${name}` }).click();
  await expect(page.getByText(name)).toHaveCount(0);
});

test("a review says why it waits and what each answer does", async ({ page }) => {
  await enterDemo(page, "operator");
  await page.goto("/risk");
  await page.locator('a[href^="/risk/reviews/"]').first().click();
  await expect(page.getByRole("heading", { name: "Why somebody should look" })).toBeVisible();
  await page.getByText("It is fraud").click();
  await expect(page.getByRole("button", { name: "Settle as fraud" })).toBeEnabled();
  await page.getByText("It is fine").click();
  await expect(page.getByRole("button", { name: "Settle as fine" })).toBeEnabled();
});

test("money passed along is seen across payments, and its next transfer waits", async ({ page }) => {
  await enterDemo(page, "operator");
  await page.goto("/risk/patterns");
  const seen = page.getByRole("link", { name: "Money passed along" });
  // Three from the demo's own trouble, and more where the thief was watched as well.
  await expect(seen.nth(2)).toBeAttached();
  await expect(page.getByText("3 transfers in a row").first()).toBeAttached();
  await seen.first().click();
  await expect(page).toHaveURL(/\/customers\/buyer\//);
  await page.goto("/risk");
  await page.getByText("passed on money within an hour of getting it").filter({ visible: true }).first().waitFor();
});
