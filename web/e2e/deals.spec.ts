import { expect, test } from "@playwright/test";
import { anotherPhone, expectUsable, newEmail, newLink, newShop, payByCard, signInAsBuyer } from "./support";

test("a shop sells a deal, a regular buys it from their wallet, and both see what is left to spend", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/dashboard/deals");
  await expect(page.getByRole("heading", { name: "Give regulars a reason to stay" })).toBeVisible();
  await page.getByRole("button", { name: "New deal" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("They get (USD)").fill("80");
  await expect(dialog.getByText("The most you can give for $50 is $75.")).toBeVisible();
  await expect(dialog.getByRole("button", { name: "Put it on sale" })).toBeDisabled();
  await dialog.getByLabel("They get (USD)").fill("55");
  await expect(dialog.getByTestId("deal-preview")).toContainText("Pay $50, get $55");
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Put it on sale" }).click();
  const row = page.getByTestId("deal-5000-5500");
  await expect(row).toContainText("On sale");
  await expectUsable(page);

  const address = await newLink(page, "Flat white", "5");
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(address);
  await buyer.getByRole("button", { name: /^jwallet balance/ }).click();
  await signInAsBuyer(buyer, newEmail("regular"));
  await payByCard(buyer, "$5.00");
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  await expect(buyer.getByTestId("prepaid-here")).toContainText("Come here often?");
  await expectUsable(buyer);

  await buyer.goto(address);
  await expect(buyer.getByTestId("deal-offer")).toContainText("Covers this and leaves $50 for next time");
  await expectUsable(buyer);

  await buyer.goto("/wallet");
  const shop = buyer.getByTestId("prepaid-shops");
  await expect(shop).toContainText("Pay ahead and get a little more");
  await expectUsable(buyer);
  await shop.getByRole("button", { name: "Pay $50, get $55 at Reed Bakes" }).click();
  await buyer.waitForURL("**/checkout/**");
  await expect(buyer.getByTestId("amount-due")).toHaveText("$50.00");
  await expect(buyer.getByText("$55 to spend for $50")).toBeVisible();
  await expectUsable(buyer);
  await buyer.getByRole("button", { name: "Pay $50.00" }).click();
  await expect(buyer.getByTestId("prepaid-here")).toContainText("$55.00");
  await expectUsable(buyer);

  await buyer.goto("/wallet");
  await expect(shop).toContainText("$55.00");
  await expect(shop).toContainText("Used first when you pay here");
  await expectUsable(buyer);

  await page.goto("/dashboard/deals");
  await expect(row).toContainText("1 sold");
  await expect(row).toContainText("$55.00 still to spend");
  await row.getByRole("button", { name: "Stop Pay $50, get $55" }).click();
  await dialog.getByRole("button", { name: "Stop the deal" }).click();
  await expect(row).toContainText("Stopped");
  await buyer.goto("/wallet");
  await expect(shop).toContainText("$55.00");
  await expect(shop.getByRole("button")).toHaveCount(0);
});

test("a regular takes a deal while paying, then goes back and pays with it", async ({ page, browser }, info) => {
  test.setTimeout(90_000);
  await newShop(page);
  await page.goto("/dashboard/deals");
  await page.getByRole("button", { name: "New deal" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Put it on sale" }).click();
  await expect(page.getByTestId("deal-5000-5500")).toContainText("On sale");
  const small = await newLink(page, "Flat white", "5");
  const big = await newLink(page, "Cake", "60");
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(big);
  await buyer.getByRole("button", { name: /^jwallet balance/ }).click();
  await signInAsBuyer(buyer, newEmail("regular"));
  await expect(buyer.getByRole("group", { name: "How would you like to pay?" })).toBeVisible();
  // The only deal does not cover this.
  await expect(buyer.getByTestId("amount-due")).toHaveText("$60.00");
  await expect(buyer.getByTestId("deal-offer")).toHaveCount(0);

  await buyer.goto(small);
  const seen = (id: string) => buyer.getByTestId(id).filter({ visible: true });
  const offer = seen("deal-offer");
  await expectUsable(buyer);
  await offer.getByRole("button").click();
  await expect(buyer.getByText("$55 to spend for $50")).toBeVisible();
  await payByCard(buyer, "$50.00");
  await buyer.getByRole("link", { name: "Back to what you were paying for" }).click();
  await expect(buyer).toHaveURL(small);
  await expect(seen("paid-ahead")).toContainText("$5.00 off now. $50.00 stays for next time.");
  await expect(offer).toHaveCount(0);
  await buyer.getByRole("button", { name: "Pay with what you paid ahead" }).click();
  await expect(seen("prepaid-here")).toContainText("$50.00");

  // With $50 left, the $10 they are short of is what a deal has to cover.
  await buyer.goto(big);
  await expect(seen("amount-due")).toHaveText("$10.00");
  await expect(offer).toContainText("Covers this and leaves $45 for next time");
  await expectUsable(buyer);
  await buyer.getByRole("switch").click();
  await expect(offer).toHaveCount(0);
});

test("a shop sells ten drinks for the price of nine", async ({ page }) => {
  await newShop(page);
  await page.goto("/dashboard/deals");
  await page.getByRole("button", { name: "New deal" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByText("Something you sell").click();
  await dialog.getByLabel("What is it?").fill("Flat white");
  await dialog.getByLabel("Price of one").fill("5");
  await expect(dialog.getByTestId("deal-preview")).toContainText("Flat white, 10 for the price of 9");
  await expect(dialog.getByTestId("deal-preview")).toContainText("Pay $45, get $50");
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Put it on sale" }).click();
  await expect(page.getByTestId("deal-4500-5000")).toContainText("Flat white, 10 for the price of 9");
  await expectUsable(page);
});
