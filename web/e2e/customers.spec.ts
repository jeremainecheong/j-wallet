import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

const find = async (page: Page, text: string) => {
  await page.getByLabel("Email, name, shop or order").fill(text);
  await page.keyboard.press("Enter");
};

test("support finds a buyer by name, stops them sending money and undoes it", async ({ page }, info) => {
  await enterDemo(page, "operator");
  await page.goto("/customers");
  await find(page, "nobody.has.this@name.example");
  await expect(page.getByRole("heading", { name: /Nobody matches/ })).toBeVisible();
  await expectUsable(page);

  // One buyer for each browser, because both run at once.
  const [text, name] = info.project.name === "phone" ? ["maya", "Maya Brandt"] : ["ines.cal", "Ines Calder"];
  await find(page, text);
  await expectUsable(page);
  expect(page.url()).not.toContain(text);
  await page.getByRole("link", { name }).click();
  await expect(page.getByRole("heading", { level: 1, name })).toBeVisible();
  await expect(page.getByRole("heading", { name: "What happened" })).toBeVisible();
  await expectUsable(page);

  const note = `Called us ${Date.now()}`;
  await page.getByRole("button", { name: "Stop sending money" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByRole("button", { name: "Stop sending money" }).click();
  await expect(dialog, "a reason is required").toBeVisible();
  await expectUsable(page);
  await dialog.getByLabel("They asked for it").check();
  await dialog.getByLabel(/^Note for other staff/).fill(note);
  await dialog.getByRole("button", { name: "Stop sending money" }).click();
  await expect(dialog).toHaveCount(0);
  const stopped = page.getByRole("alert").filter({ hasText: note });
  await expect(stopped).toContainText("Sending money is stopped");
  await expectUsable(page);

  await stopped.getByRole("button", { name: "Allow again" }).click();
  await dialog.getByRole("button", { name: "Allow again" }).click();
  await expect(stopped).toHaveCount(0);
  await page.getByRole("link", { name: "Account", exact: true }).click();
  await expect(page.getByRole("listitem").filter({ hasText: "Send money to people: allowed again" }).first()).toBeVisible();
  await expect(page.getByRole("listitem").filter({ hasText: note }).first()).toBeVisible();

  await test.step("and going back finds the results again", async () => {
    await page.getByRole("link", { name: "Customers", exact: true }).first().click();
    await expect(page.getByRole("link", { name })).toBeVisible();
  });
});

test("support finds a shop and follows an order number from it", async ({ page }) => {
  await enterDemo(page, "operator");
  await page.goto("/customers");
  await find(page, "fern");
  // The live shop beside it has the same name.
  await page.getByRole("listitem").filter({ hasText: "Shop, test" }).getByRole("link", { name: "Fern & Field Coffee" }).click();
  await page.getByRole("link", { name: "Refunds", exact: true }).click();
  await expect(page.getByText("Refunded a buyer").first()).toBeVisible();
  await expect(page.getByText("Payout to their bank")).toHaveCount(0);
  await page.getByRole("link", { name: "Payouts", exact: true }).click();
  await expect(page.getByText("Payout to their bank").first()).toBeVisible();
  await expectUsable(page);
  const number = await page.getByRole("link", { name: "Follow the money" }).first().getAttribute("href");

  await page.goto("/customers");
  await find(page, new URL(number!, page.url()).searchParams.get("q")!);
  await expect(page.getByRole("listitem").filter({ hasText: "Shop, test" })).toContainText("Payout of USD");
});
