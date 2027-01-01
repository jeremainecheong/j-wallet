import { expect, test } from "@playwright/test";
import { enterDemo, newShop } from "./support";

// Next keeps the last pages with all that was typed and shown on them. Going back may show that again, a link may not.

test("a page opened by a link starts over, and going back finds it as it was", async ({ page }) => {
  const question = page.getByLabel("What happened?").filter({ visible: true });
  const follow = (name: string) => page.getByRole("contentinfo").getByRole("link", { name, exact: true }).filter({ visible: true }).click();
  await page.goto("/help");
  await follow("Contact us");
  await question.fill("I was charged twice.");
  await follow("Help centre");
  await page.waitForURL("**/help");
  await page.goBack();
  await expect(question).toHaveValue("I was charged twice.");
  await follow("Help centre");
  await page.waitForURL("**/help");
  await follow("Contact us");
  await expect(question).toHaveValue("");
});

test("a window that led to another page is closed when somebody comes back", async ({ page }) => {
  await newShop(page);
  const dialog = page.getByRole("dialog");
  await page.getByRole("button", { name: "New order" }).first().click();
  await dialog.getByLabel("Amount in US dollars").fill("12");
  await dialog.getByRole("button", { name: "Create order" }).click();
  await dialog.getByRole("link", { name: "View order" }).click();
  await page.waitForURL("**/dashboard/orders/**");
  await page.goBack();
  await expect(page.getByRole("button", { name: "New order" }).filter({ visible: true }).first()).toBeEnabled();
  await expect(dialog).toHaveCount(0);
});

test("a list keeps its search for who comes back to it, and the menu shows all of it again", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/customers");
  const box = page.getByLabel("Search customers");
  await box.fill("a");
  await page.waitForURL("**/customers?q=a");
  await page.locator('main a[href^="/dashboard/customers/"]:not([href*="messages"])').first().click();
  await page.waitForURL(/\/customers\/[^?]+$/);
  await page.locator("main").getByRole("link", { name: "Customers", exact: true }).filter({ visible: true }).click();
  await page.waitForURL("**/customers?q=a");
  await expect(box.filter({ visible: true })).toHaveValue("a");

  await page.getByRole("complementary").getByRole("link", { name: "Customers", exact: true }).click();
  await page.waitForURL("**/dashboard/customers");
  await expect(box.filter({ visible: true })).toHaveValue("");
});
