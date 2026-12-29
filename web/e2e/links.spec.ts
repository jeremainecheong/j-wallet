import { expect, test } from "@playwright/test";
import { expectUsable, fillInCode, newEmail } from "./support";

test("a shop sells its last seat from a payment link, to someone without an account", async ({ page, browser }, info) => {
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("shop"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await page.getByLabel("Your name").fill("Sam Reed");
  await page.getByLabel("Business name").fill("Reed Bakes");
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");

  await page.goto("/dashboard/links");
  await page.getByRole("button", { name: "New link" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("What are you selling?").fill("Bread class");
  await dialog.getByLabel("Amount (USD)").fill("abc");
  await dialog.getByRole("button", { name: "Create link" }).click();
  await expect(dialog.getByText("That did not go through")).toBeVisible();
  await expect(dialog.getByLabel("What are you selling?")).toHaveValue("Bread class");
  await dialog.getByLabel("Amount (USD)").fill("40");
  await dialog.getByLabel("How many?").fill("1");
  await dialog.getByRole("button", { name: "Create link" }).click();
  await expect(dialog.getByRole("heading", { name: "Bread class is on sale" })).toBeVisible();
  await expectUsable(page);
  const address = await dialog.getByRole("link", { name: "Preview" }).getAttribute("href");
  await dialog.getByRole("link", { name: "View link" }).click();
  await expect(page.getByText("Nobody has bought this yet")).toBeVisible();
  await expectUsable(page);

  const other = await browser.newContext(info.project.use);
  const buyer = await other.newPage();
  await buyer.goto(address!);
  await expect(buyer.getByText("Only one left")).toBeVisible();
  await expect(buyer.getByTestId("amount-due")).toContainText("40.00");
  await expectUsable(buyer);
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").first().click();
  await buyer.getByRole("button", { name: "Pay $40.00" }).click();
  await expect(buyer.getByText("Paid. That was it.")).toBeVisible();
  await expectUsable(buyer);

  await test.step("the next person finds it sold out", async () => {
    await buyer.goto(address!);
    await expect(buyer.getByRole("heading", { name: "Sold out" })).toBeVisible();
    await expectUsable(buyer);
    await buyer.goto(`${address}/poster`);
    await expect(buyer.getByRole("img", { name: /QR code/ })).toBeVisible();
    await expectUsable(buyer);
  });
  await other.close();

  await page.reload();
  await expect(page.getByText("1 of 1 gone")).toBeVisible();
  await expect(page.getByText("$40.00").first()).toBeVisible();
  await expectUsable(page);
});
