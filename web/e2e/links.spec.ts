import { expect, test } from "@playwright/test";
import { expectUsable, newShop, payByCard } from "./support";

test("a shop sells its last seat from a payment link, to someone without an account", async ({ page, browser }, info) => {
  await newShop(page);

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
  await expect(buyer.getByTestId("amount-due")).toHaveText("$40.00");
  await expectUsable(buyer);
  await payByCard(buyer, "$40.00");
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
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
