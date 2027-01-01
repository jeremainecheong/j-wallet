import { expect, test } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

// Decides about one shop only, so that specs running beside it find their features on.
test("staff take a feature from one shop, the shop is told, and get it back", async ({ page, browser }, info) => {
  // One feature for each browser, because both run at once.
  const [key, name, path] = info.project.name === "phone" ? ["discounts", "discount codes", "discounts"] : ["gift_cards", "gift cards", "gift-cards"];
  const shop = await (await browser.newContext()).newPage();
  await enterDemo(shop, "merchant");

  await enterDemo(page, "operator");
  await page.goto("/customers");
  await page.getByLabel("Email, name, shop or order").fill("Fern & Field");
  await page.keyboard.press("Enter");
  // The one its dashboard opens here. Its live twin has the same name, and either may come first.
  await page.getByRole("listitem").filter({ hasText: "Shop, test" }).getByRole("link", { name: "Fern & Field" }).click();
  await expect(page.getByRole("heading", { level: 2, name: "Features" })).toBeVisible();
  await expectUsable(page);

  await page.getByRole("button", { name: `Turn off ${name} for Fern & Field` }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Why, for other staff").fill("Trying the switch");
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Turn off" }).click();
  await expect(dialog).toHaveCount(0);
  try {
    await expect(page.getByText("Chosen for this shop")).toBeVisible();
    await expect(async () => {
      await shop.goto(`/dashboard/${path}`);
      await expect(shop.getByText("We have paused this for a moment")).toBeVisible({ timeout: 2_000 });
    }).toPass();
    await expectUsable(shop);

    await page.goto(`/features/${key}`);
    await expect(page.getByText("On, except at 1 shop")).toBeVisible();
    await expect(page.getByText("Trying the switch").first()).toBeVisible();
    await expectUsable(page);
  } finally {
    await page.goto(`/features/${key}`);
    await page.getByRole("button", { name: `Treat Fern & Field like other shops: ${name}` }).click();
    await page.getByRole("dialog").getByRole("button", { name: "Like other shops" }).click();
  }
  await expect(page.getByText("On for everyone")).toBeVisible();
  await expect(async () => {
    await shop.goto(`/dashboard/${path}`);
    await expect(shop.getByText("We have paused this for a moment")).toHaveCount(0);
  }).toPass();
});
