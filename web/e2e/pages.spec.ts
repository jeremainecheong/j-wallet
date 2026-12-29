import { expect, test } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

const PAGES = {
  buyer: ["/wallet", "/wallet?view=activity", "/wallet?view=cards", "/wallet?view=account", "/wallet/verify"],
  merchant: ["/dashboard", "/dashboard/payouts", "/dashboard/rewards", "/dashboard/disputes", "/dashboard/webhooks", "/dashboard/api-keys", "/dashboard/team", "/dashboard/billing", "/dashboard/settings"],
  operator: ["/recon", "/disputes", "/ledger", "/audit"],
} as const;

for (const role of ["buyer", "merchant", "operator"] as const) {
  for (const theme of ["light", "dark"] as const) {
    test(`every ${role} page can be used by everyone, ${theme}`, async ({ page, isMobile }) => {
      await page.emulateMedia({ colorScheme: theme });
      // The narrowest phone still sold, which is also a desktop zoomed to 400%.
      if (isMobile && theme === "dark") await page.setViewportSize({ width: 320, height: 640 });
      await enterDemo(page, role);
      for (const path of PAGES[role]) {
        await page.goto(path);
        await expectUsable(page);
      }
    });
  }
}

test("anyone can read the pages in front of the door", async ({ page, isMobile }) => {
  if (isMobile) await page.setViewportSize({ width: 320, height: 640 });
  for (const path of ["/", "/pricing", "/demo", "/sign-up", "/sign-in", "/docs", "/docs/quickstart", "/docs/api/orders", "/ops/sign-in", "/no-such-page"]) {
    await page.goto(path);
    await expectUsable(page);
  }
});

test("support finds a dispute and follows its money", async ({ page }) => {
  await enterDemo(page, "operator");
  await page.goto("/disputes?view=all");
  await page.getByRole("link", { name: "Fern & Field Coffee" }).first().click();
  await expect(page.getByRole("heading", { level: 1, name: /Fern & Field Coffee/ })).toBeVisible();
  await expectUsable(page);
  await page.getByRole("link", { name: "Dispute fee" }).click();
  await expect(page.getByText(/all balanced/)).toBeVisible();
  await expectUsable(page);
});
