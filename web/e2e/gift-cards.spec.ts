import { expect, test, type Page } from "@playwright/test";
import { anotherPhone, expectUsable, newEmail, newLink, newShop, payByCard, signInAsBuyer } from "./support";

async function useCard(buyer: Page, code: string) {
  await buyer.getByRole("button", { name: "Add a code or gift card" }).click();
  await buyer.getByLabel("Code or gift card").fill(code);
  await buyer.getByRole("button", { name: "Apply" }).click();
}

test("a gift card is sold, spent in parts by a stranger, saved to a wallet and finished there", async ({ page, browser }, info) => {
  test.slow();
  await newShop(page);
  const address = await newLink(page, "Bread class", "20");
  await page.goto("/dashboard/gift-cards");
  await expectUsable(page);
  await page.getByRole("button", { name: "Sell gift cards" }).click();
  await expect(page.getByText("Nobody has bought one yet.")).toBeVisible();
  await expectUsable(page);
  const shopPage = (await page.getByRole("link", { name: "Preview" }).getAttribute("href"))!;

  const giver = await anotherPhone(browser, info);
  await giver.goto(shopPage);
  await giver.getByText("Other", { exact: true }).click();
  await giver.getByLabel("Amount (USD)").fill("3");
  await expect(giver.getByText("Choose an amount from $5 to $500.")).toBeVisible();
  await giver.getByLabel("Amount (USD)").fill("30");
  await giver.getByLabel("For", { exact: true }).fill("Ana");
  await giver.getByLabel("From", { exact: true }).fill("Theo");
  await giver.getByLabel("Message (optional)").fill("Happy birthday!");
  await expect(giver.getByTestId("gift-face")).toContainText("Happy birthday!");
  await expect(giver.getByTestId("gift-amount").filter({ visible: true })).toHaveText("$30.00");
  await expectUsable(giver);
  await giver.getByRole("button", { name: "Continue with $30.00" }).click();
  await giver.waitForURL("**/checkout/*");
  await expect(giver.getByRole("button", { name: "Add a code or gift card" })).toHaveCount(0);
  await payByCard(giver, "$30.00");
  await expect(giver.getByTestId("gift-ready")).toContainText("Your $30.00 gift card is ready");
  await expectUsable(giver);
  const card = (await giver.getByRole("link", { name: "See the card" }).getAttribute("href"))!;
  await giver.context().close();

  const friend = await anotherPhone(browser, info);
  await friend.goto(card);
  await expect(friend.getByTestId("gift-face")).toContainText("From Theo");
  const code = (await friend.getByTestId("gift-code").textContent())!;
  await expectUsable(friend);

  await test.step("without an account it pays a whole order, and the rest stays on it", async () => {
    await friend.goto(address);
    await useCard(friend, code);
    await expect(friend.getByTestId("paid-ahead")).toContainText("$20.00 off now. $10.00 stays for next time.");
    await expectUsable(friend);
    await friend.getByRole("button", { name: "Remove the gift card" }).click();
    await expect(friend.getByTestId("amount-due")).toHaveText("$20.00");
    await useCard(friend, code);
    await friend.getByRole("button", { name: "Pay with your gift card" }).click();
    await expect(friend.getByText("Your gift card still has $10.00.")).toBeVisible();
    await expectUsable(friend);
  });

  await test.step("a card pays what the gift card does not", async () => {
    await friend.goto(address);
    await useCard(friend, code);
    await expect(friend.getByTestId("amount-due")).toHaveText("$10.00");
    await expect(friend.getByText("$20.00 less $10.00 from your gift card")).toBeVisible();
    await friend.reload();
    await expect(friend.getByTestId("amount-due")).toHaveText("$10.00");
    await friend.getByRole("button", { name: "Remove the gift card" }).click();
    await expect(friend.getByTestId("amount-due")).toHaveText("$20.00");
  });

  await test.step("saved to a wallet it is used without its code, and by nobody else", async () => {
    await friend.goto(card);
    await expect(friend.getByTestId("gift-amount").filter({ visible: true })).toHaveText("$10.00");
    await friend.getByRole("button", { name: "Save it to your wallet" }).click();
    await signInAsBuyer(friend, newEmail("gift"));
    await expect(friend.getByRole("heading", { name: "It is in your wallet" })).toBeVisible();
    await expectUsable(friend);

    const stranger = await anotherPhone(browser, info);
    await stranger.goto(card);
    await expect(stranger.getByText("This card is in someone’s wallet")).toBeVisible();
    await expect(stranger.getByText("Happy birthday!")).toHaveCount(0);
    await expectUsable(stranger);
    await stranger.goto(address);
    await useCard(stranger, code);
    await expect(stranger.getByText("Someone has already saved this gift card to their wallet.")).toBeVisible();
    await stranger.context().close();

    await friend.goto(address);
    await expect(friend.getByTestId("amount-due")).toHaveText("$10.00");
    await payByCard(friend, "$10.00");
    await expect(friend.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
    await friend.goto(card);
    await expect(friend.getByText("All of it has been spent.")).toBeVisible();
    await expectUsable(friend);
  });
  await friend.context().close();

  await page.goto("/dashboard/gift-cards");
  await expect(page.getByTestId("sold-gift-card")).toContainText("Spent");
  await expect(page.getByText("1 sold. $0.00 is still on them")).toBeVisible();
  await expectUsable(page);
  await page.getByRole("button", { name: "Stop selling" }).click();
  await expect(page.getByRole("heading", { name: "Not on sale" })).toBeVisible();
  const late = await anotherPhone(browser, info);
  await late.goto(shopPage);
  await expect(late.getByText("No gift cards here").filter({ visible: true })).toBeVisible();
  await late.context().close();
});
