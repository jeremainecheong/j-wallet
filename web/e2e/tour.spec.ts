import { expect, test } from "@playwright/test";
import { expectUsable } from "./support";

test("a visitor follows one sale from the customer to the shop to the back office", async ({ page }) => {
  await page.goto("/demo");
  await expectUsable(page);
  await page.getByRole("button", { name: "Follow one sale" }).click();
  const guide = page.getByRole("region", { name: "Follow one sale" });

  await expect(guide).toContainText("You are Ines");
  const pay = page.getByRole("button", { name: /^Pay \$[\d.]+$/ });
  const price = (await pay.innerText()).match(/\$[\d.]+/)![0];
  await pay.click();
  await expect(guide).toContainText("Paid");
  await guide.getByRole("button", { name: "See it as the shop" }).click();

  await expect(guide).toContainText("Now you are the shop");
  await expect(page.getByRole("main")).toContainText(price);
  await guide.getByRole("button", { name: "Look behind the counter" }).click();

  await expect(guide).toContainText("Now you are the back office");
  await expect(page.getByRole("main")).toContainText("all balanced");
  await expectUsable(page);
  await guide.getByRole("button", { name: "Try to change it" }).click();

  await expect(guide).toContainText("Nobody can change it");
  await expect(page.getByRole("heading", { level: 1 })).toContainText("None can change behind your back");
  await guide.getByRole("button", { name: "Finish" }).click();
  await page.waitForURL("**/demo");
  await expect(guide).toHaveCount(0);
});

test("a tour can be left, and found again when the visitor wanders off", async ({ page }) => {
  await page.goto("/demo");
  await page.getByRole("button", { name: "Follow one sale" }).click();
  const guide = page.getByRole("region", { name: "Follow one sale" });
  await expect(guide).toContainText("You are Ines");
  await page.goto("/wallet");
  await guide.getByRole("link", { name: "Back to your sale" }).click();
  await page.waitForURL("**/checkout/**");
  await guide.getByRole("button", { name: "Leave the tour" }).click();
  await expect(guide).toHaveCount(0);
  await expect(page.getByRole("button", { name: /Demo controls/ })).toBeVisible();
});

test("anyone can watch a shop change databases", async ({ page }) => {
  await page.goto("/demo");
  await page.getByRole("link", { name: /Move a shop while it sells/ }).click();
  await expect(page.getByRole("heading", { level: 1 })).toContainText("Keep selling");
  await expectUsable(page);
  await page.getByRole("button", { name: "See it move over" }).click();
  await expect(page.getByRole("heading", { name: "The door is shut" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Open on the other side" })).toBeVisible();
  const slider = page.getByRole("slider", { name: "Move through the run" });
  await slider.press("End");
  await expect(slider).toHaveAttribute("aria-valuetext", /Home again/);
});
