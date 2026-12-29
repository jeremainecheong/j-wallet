import { expect, test, type Locator } from "@playwright/test";
import { expectUsable, newEmail, signInAsBuyer } from "./support";

test("a new buyer adds money and sends some to a friend", async ({ page, browser }, info) => {
  const friend = newEmail("friend");
  const other = await browser.newContext(info.project.use);
  const theirs = await other.newPage();
  await theirs.goto("/wallet");
  await signInAsBuyer(theirs, friend);
  await expect(theirs.getByTestId("wallet-balance")).toContainText("$0.00");

  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("buyer"));
  await expect(page.getByTestId("wallet-balance")).toContainText("$0.00");
  await expectUsable(page);

  await page.getByRole("button", { name: "Test funds" }).click();
  await page.locator("#fund-amount").fill("50");
  await page.getByRole("button", { name: /^Add \$/ }).click();
  await expect(page.getByTestId("wallet-balance")).toContainText("$50.00");

  await page.getByRole("button", { name: "Send", exact: true }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("First name").fill("Kim");
  await dialog.getByLabel("Last name").fill("Tan");
  await dialog.locator("button[type=submit]").click();
  await dialog.locator("#send-to").fill(friend);
  await dialog.locator("#send-amount").fill("12.50");
  await dialog.locator("button[type=submit]").click();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByTestId("wallet-balance")).toContainText("$37.50");

  await theirs.reload();
  await expect(theirs.getByTestId("wallet-balance")).toContainText("$12.50");
  await other.close();
});

test("a buyer splits a bill and the other person pays their share", async ({ page, browser }, info) => {
  const friend = newEmail("friend");
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("buyer"));
  await page.getByRole("button", { name: "Request", exact: true }).click();
  const ask = page.getByRole("dialog");
  await ask.getByLabel("First name").fill("Kim");
  await ask.getByLabel("Last name").fill("Tan");
  await ask.locator("button[type=submit]").click();
  await ask.locator("#request-amount").fill("25.01");
  await ask.locator("#request-people").fill(`${friend},`);
  await ask.getByRole("switch").click();
  await ask.getByRole("button", { name: "Ask for $12.50" }).click();
  await expect(ask).toHaveCount(0);
  await expect(page.getByTestId("asks")).toContainText("Waiting");
  await expectUsable(page);

  // Someone who had no wallet when they were asked.
  const other = await browser.newContext(info.project.use);
  const theirs = await other.newPage();
  await theirs.goto("/wallet");
  await signInAsBuyer(theirs, friend);
  await theirs.getByRole("button", { name: "Test funds" }).click();
  await theirs.locator("#fund-amount").fill("20");
  await theirs.getByRole("button", { name: /^Add \$/ }).click();
  await expect(theirs.getByTestId("wallet-balance")).toContainText("$20.00");
  await theirs.locator("a[href^='/requests/']").first().click();
  await expect(theirs.getByTestId("request-amount")).toContainText("$12.50");
  await theirs.getByLabel("First name").fill("Lee");
  await theirs.getByLabel("Last name").fill("Ong");
  await theirs.getByRole("button", { name: "Continue" }).click();
  await expectUsable(theirs);
  await theirs.getByRole("button", { name: "Pay $12.50" }).click();
  await expect(theirs.getByTestId("request-closed")).toBeVisible();
  await other.close();

  await page.goto("/wallet");
  await expect(page.getByTestId("wallet-balance")).toContainText("$12.50");
});

test("a wallet can be opened with the keyboard alone", async ({ page, isMobile }) => {
  test.skip(isMobile, "phones have no Tab key");
  const tabTo = async (target: Locator) => {
    for (let i = 0; i < 12; i++) {
      if (await target.evaluate((element) => element === document.activeElement)) return;
      await page.keyboard.press("Tab");
    }
    await expect(target).toBeFocused();
  };
  await page.goto("/wallet");
  await expect(page.locator("#sign-in-email")).toBeVisible();
  // The form takes the focus as it opens; begin from the top of the page like someone looking around.
  await page.evaluate(() => (document.activeElement as HTMLElement | null)?.blur());
  await tabTo(page.getByRole("link", { name: "Skip to the page" }));
  await page.keyboard.press("Enter");
  await tabTo(page.locator("#sign-in-email"));
  await page.keyboard.type(newEmail("keys"));
  await page.keyboard.press("Enter");
  const fillIn = page.getByRole("button", { name: "Fill in", exact: true });
  await expect(fillIn).toBeVisible();
  await tabTo(fillIn);
  await page.keyboard.press("Enter");
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
});
