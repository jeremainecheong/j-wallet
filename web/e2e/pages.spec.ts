import { expect, test } from "@playwright/test";
import { enterDemo, expectUsable, pagesOf } from "./support";

for (const role of ["buyer", "merchant", "operator"] as const) {
  for (const theme of ["light", "dark"] as const) {
    test(`every ${role} page can be used by everyone, ${theme}`, async ({ page, isMobile }) => {
      test.slow(); // some thirty pages one after another
      await page.emulateMedia({ colorScheme: theme });
      // The narrowest phone still sold, which is also a desktop zoomed to 400%.
      if (isMobile && theme === "dark") await page.setViewportSize({ width: 320, height: 640 });
      await enterDemo(page, role);
      for await (const path of pagesOf(page, role)) {
        await page.goto(path);
        await expectUsable(page);
      }
    });
  }
}

test("anyone can read the pages in front of the door", async ({ page, isMobile }) => {
  if (isMobile) await page.setViewportSize({ width: 320, height: 640 });
  for (const path of ["/", "/pricing", "/status", "/help", "/help/refunds", "/help/contact", "/terms", "/privacy", "/security", "/demo", "/demo/engine", "/demo/thief", "/demo/race", "/demo/region", "/engineering", "/demo/move", "/demo/cells", "/books", "/sign-up", "/sign-in", "/docs", "/docs/quickstart", "/docs/website", "/docs/woocommerce", "/docs/api/orders", "/ops/sign-in", "/no-such-page"]) {
    await page.goto(path);
    await expectUsable(page);
  }
});

test("support finds a dispute and follows its money", async ({ page }) => {
  await enterDemo(page, "operator");
  await page.goto("/disputes?view=all");
  await page.getByRole("link", { name: "Fern & Field" }).first().click();
  await expect(page.getByRole("heading", { level: 1, name: /Fern & Field/ })).toBeVisible();
  await expectUsable(page);
  await page.getByRole("link", { name: "Dispute fee" }).click();
  await expect(page.getByText(/all balanced/)).toBeVisible();
  await expectUsable(page);
});
