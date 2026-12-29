import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

async function openPayOut(page: Page) {
  await page.goto("/dashboard/payouts");
  const button = page.getByRole("button", { name: "Pay out now" });
  await expect(button).toBeEnabled({ timeout: 45_000 });
  await button.click();
  return page.getByRole("dialog");
}

// Everyone walks into the same shop, and it sends one payout at a time and has
// one schedule. So each screen size only looks at both forms, and sends one.
test("both forms work at every size", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/payouts");
  await page.getByRole("button", { name: "Change when payouts go out" }).click();
  await page.getByRole("dialog").getByText("Every month", { exact: true }).click();
  await expectUsable(page);
  await page.keyboard.press("Escape");
  await openPayOut(page);
  await expectUsable(page);
});

test("a shop pays itself out instantly and watches it land", async ({ page }, info) => {
  test.skip(info.project.name !== "desktop", "sent once, on the desktop");
  await enterDemo(page, "merchant");
  const dialog = await openPayOut(page);
  await expect(dialog.getByText("Within 30 minutes, any day")).toBeVisible();
  await expectUsable(page);

  await test.step("an amount it does not have is explained at once", async () => {
    await dialog.getByLabel("Amount in US dollars").fill("999999");
    await expect(dialog.getByText(/^You can pay out up to \$/)).toBeVisible();
    await expect(dialog.getByRole("button", { name: "Pay out", exact: true })).toBeDisabled();
  });
  await dialog.getByLabel("Amount in US dollars").fill("12");
  await expect(dialog.getByTestId("payout-lands")).toHaveText("$12.00");
  await dialog.getByText("Instant", { exact: true }).click();
  await expect(dialog.getByTestId("payout-lands")).toHaveText("$11.50");
  await dialog.getByRole("button", { name: "Pay out $11.50" }).click();
  await expect(dialog.getByRole("heading", { name: "$11.50 is on its way" })).toBeVisible();
  await expectUsable(page);

  await dialog.getByRole("link", { name: "Follow this payout" }).click();
  await page.waitForURL("**/dashboard/payouts/*");
  await expect(page.getByText("You asked for it")).toBeVisible();
  await expect(page.getByText("Instant, $0.50 fee")).toBeVisible();
  await expect(page.getByRole("list", { name: "Progress" }).getByText("In your bank")).toBeVisible();
  // Nobody reloads: the page says so when the bank has it.
  await expect(page.getByText("Expected by")).toHaveCount(0, { timeout: 50_000 });
  await expectUsable(page);
});

test("a shop chooses when its payouts go out", async ({ page }, info) => {
  test.skip(info.project.name !== "phone", "saved once, on the phone");
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/payouts");
  const dialog = page.getByRole("dialog");
  await page.getByRole("button", { name: "Change when payouts go out" }).click();
  await dialog.getByText("Every month", { exact: true }).click();
  await dialog.getByLabel("On which date").click();
  await page.getByRole("option", { name: "The last day" }).click();
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(dialog).toBeHidden();
  await expect(page.getByText(/^The last day of every month/)).toBeVisible();

  await page.getByRole("button", { name: "Change when payouts go out" }).click();
  await dialog.getByText("Every week", { exact: true }).click();
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(page.getByText(/^Every Monday/)).toBeVisible();
  await expectUsable(page);
});
