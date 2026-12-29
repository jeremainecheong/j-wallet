import { expect, test } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

test("a shop sends its server a test event and sees what it answered", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/webhooks");
  await page.getByRole("button", { name: "Send a test" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("button", { name: "Send test event" }).click();
  await expect(dialog.getByText("Your server received it")).toBeVisible();
  await expectUsable(page);
  await dialog.getByRole("link", { name: "See what was sent" }).click();
  await expect(page.getByRole("heading", { name: "What your server answered" })).toBeVisible();
  await expect(page.getByText('"test_event": true')).toBeVisible();
  await expect(page.getByText("Answered 200")).toBeVisible();
  await expectUsable(page);
});
