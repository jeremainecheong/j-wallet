import { readFile } from "node:fs/promises";
import { expect, test } from "@playwright/test";
import { enterDemo, expectUsable, fillInCode, fromElsewhere, newEmail, signInAsBuyer } from "./support";

test("a new shop signs up, sends a link and is paid by a new buyer", async ({ page, browser }, info) => {
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("shop"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await expectUsable(page);

  await test.step("a mistake does not cost what was typed", async () => {
    await page.getByLabel("Your name").fill("Sam Reed");
    await page.getByLabel("Business name").fill("   ");
    await page.getByRole("button", { name: "Open my business" }).click();
    await expect(page.getByText("That did not go through")).toBeVisible();
    await expect(page.getByLabel("Your name")).toHaveValue("Sam Reed");
  });
  await page.getByLabel("Business name").fill("Reed Bakes");
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");
  await expect(page.getByRole("heading", { name: "Get your first regular" })).toBeVisible();
  await expectUsable(page);

  await page.getByRole("button", { name: "New order" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("What is it for?").fill("Sourdough for Kim");
  await dialog.getByLabel("Amount in US dollars").fill("abc");
  await dialog.getByRole("button", { name: "Create order" }).click();
  await expect(dialog.getByText("Enter an amount more than zero")).toBeVisible();
  await expect(dialog.getByLabel("What is it for?")).toHaveValue("Sourdough for Kim");
  await dialog.getByLabel("Amount in US dollars").fill("24.50");
  await dialog.getByRole("button", { name: "Create order" }).click();
  await expect(dialog.getByRole("heading", { name: "Order created" })).toBeVisible();
  const link = await dialog.locator("code").innerText();
  await dialog.getByRole("button", { name: "Done" }).click();
  await expect(page.getByText("Not paid yet").locator("visible=true")).toBeVisible();

  const other = await browser.newContext(info.project.use);
  await fromElsewhere(other);
  const buyer = await other.newPage();
  await buyer.goto(link);
  await expect(buyer.getByText("$24.50").first()).toBeVisible();
  await expectUsable(buyer);
  await buyer.getByRole("button", { name: /^jwallet balance/ }).click();
  await signInAsBuyer(buyer, newEmail("buyer"));
  const pay = buyer.getByRole("button", { name: /^Pay \$[\d.]+$/ });

  await test.step("a refused card says so and lets the buyer try another", async () => {
    await buyer.getByText("Fill in a test card").click();
    await buyer.getByRole("menuitem").filter({ hasText: /declin/i }).first().click();
    await pay.click();
    await expect(buyer.locator("#checkout-error")).toBeFocused();
    await expectUsable(buyer);
  });
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").first().click();
  await pay.click();
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  await expectUsable(buyer);
  await other.close();

  await test.step("the shop sees it without reloading", async () => {
    await expect(page.getByText("Not paid yet").locator("visible=true")).toHaveCount(0);
    await page.getByRole("link", { name: "Sourdough for Kim" }).click();
    await expect(page.getByRole("heading", { name: "Sourdough for Kim" })).toBeVisible();
    await expectUsable(page);
  });

  await test.step("and can give it back", async () => {
    await page.getByRole("button", { name: "Refund", exact: true }).click();
    await page.getByRole("dialog").getByRole("button", { name: "Refund", exact: true }).click();
    await expect(page.getByRole("heading", { name: "Refunds" })).toBeVisible();
    await page.goto("/dashboard");
    await expect(page.getByRole("row", { name: /Sourdough for Kim/ }).getByText("Refunded", { exact: true }).locator("visible=true")).toBeVisible();
  });
});

test("a shop matches a payout to its bank statement, to the cent", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/payouts");
  await page.locator('main a[href^="/dashboard/payouts/"]').first().click();
  const cents = (text: string) => Math.round(Number(text.replace(/[$,]/g, "")) * 100);
  const amount = cents(await page.getByTestId("payout-amount").innerText());
  const parts = await page.locator('[data-testid^="sum-"] dd').allInnerTexts();
  expect(parts.length).toBeGreaterThan(1);
  expect(parts.reduce((sum, part) => sum + cents(part), 0)).toBe(amount);

  const saving = page.waitForEvent("download");
  await page.getByRole("link", { name: "Download spreadsheet" }).click();
  const file = await saving;
  expect(file.suggestedFilename()).toMatch(/^payout-\d{4}-\d\d-\d\d-[0-9a-f]{8}\.csv$/);
  const [head, ...rows] = (await readFile(await file.path(), "utf8")).trim().split("\r\n");
  expect(head).toContain("Net");
  // Counted from the end, because a reference may hold commas.
  expect(rows.reduce((sum, row) => sum + Math.round(Number(row.split(",").at(-4)) * 100), 0)).toBe(amount);
});
