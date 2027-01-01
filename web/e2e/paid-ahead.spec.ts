import { expect, test, type Page } from "@playwright/test";
import { anotherPhone, expectUsable, newEmail, newLink, newShop, payByCard, signInAsBuyer } from "./support";

const buyDeal = async (buyer: Page) => {
  await buyer.goto("/wallet");
  await buyer.getByTestId("prepaid-shops").getByRole("button", { name: "Pay $50, get $55 at Reed Bakes" }).click();
  await buyer.waitForURL("**/checkout/**");
  await expect(buyer.getByText("$55 to spend for $50")).toBeVisible();
  // It is what will be spent, so nothing is taken off it.
  await expect(buyer.getByTestId("amount-due")).toHaveText("$50.00");
  await expect(buyer.getByRole("button", { name: "Add a code or gift card" })).toHaveCount(0);
  await buyer.getByRole("button", { name: "Pay $50.00" }).click();
  await expect(buyer.getByTestId("prepaid-here")).toContainText("$55.00");
};

test("what a regular paid ahead is spent first, on payment links and at the till", async ({ page, browser }, info) => {
  test.setTimeout(90_000);
  await newShop(page);
  await page.goto("/dashboard/deals");
  await page.getByRole("button", { name: "New deal" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Put it on sale" }).click();
  await expect(page.getByTestId("deal-5000-5500")).toContainText("On sale");
  const small = await newLink(page, "Bread class", "20");
  const big = await newLink(page, "Cake", "60");

  const buyer = await anotherPhone(browser, info);
  await buyer.goto(small);
  await buyer.getByRole("button", { name: /^jwallet balance/ }).click();
  await signInAsBuyer(buyer, newEmail("ahead"));
  await payByCard(buyer, "$20.00");
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  await buyDeal(buyer);

  await buyer.goto(small);
  const ahead = buyer.getByTestId("paid-ahead");
  const due = buyer.getByTestId("amount-due");
  await expect(ahead).toContainText("$20.00 off now. $35.00 stays for next time.");
  await expect(due).toHaveText("$0.00");
  await expectUsable(buyer);
  await buyer.getByRole("switch").click();
  await expect(due).toHaveText("$20.00");
  await buyer.getByRole("switch").click();
  await buyer.getByRole("button", { name: "Pay with what you paid ahead" }).click();
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  await expect(buyer.getByTestId("prepaid-here")).toContainText("$35.00");
  await expectUsable(buyer);
  await buyer.reload();
  await expect(buyer.getByText("What you paid ahead", { exact: false }).first()).toBeVisible();

  await buyer.goto(big);
  await expect(due).toHaveText("$25.00");
  await expect(buyer.getByText("$60.00 less $35.00 you paid ahead")).toBeVisible();
  await expect(buyer.getByText("•••• 4242")).toBeVisible();
  await buyer.getByRole("button", { name: "Pay $25.00" }).click();
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  await expect(buyer.getByText("−$35.00")).toBeVisible();
  await buyer.goto(small);
  await expect(due).toHaveText("$20.00");
  await expect(ahead).toHaveCount(0);
  await buyDeal(buyer);

  await page.goto("/till/items");
  await page.getByRole("switch", { name: "Tips" }).click();
  await expect(page.getByText("Customers can add a tip")).toBeVisible();
  await page.goto("/till");
  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["5", "4", "0", "0"]) await page.getByRole("button", { name: key, exact: true }).click();
  await page.getByRole("button", { name: /^Charge/ }).filter({ visible: true }).click();
  const address = (await page.getByRole("link", { name: "Open the customer's page" }).getAttribute("href"))!;
  await buyer.goto(address);
  const total = buyer.getByTestId("sale-total");
  await expect(total).toHaveText("$0.00");
  await buyer.getByRole("button", { name: /^15%/ }).click();
  await expect(total).toHaveText("$7.10");
  await expectUsable(buyer);
  await expect(buyer.getByText("•••• 4242")).toBeVisible();
  await buyer.getByRole("button", { name: "Pay $7.10" }).click();
  await expect(buyer.getByRole("heading", { name: "Paid $7.10" })).toBeVisible();
  await expect(buyer.getByText("−$55.00")).toBeVisible();
  await expectUsable(buyer);
  await page.goto("/till/day");
  await expect(page.getByText("$55.00 had been paid ahead")).toBeVisible();
});
