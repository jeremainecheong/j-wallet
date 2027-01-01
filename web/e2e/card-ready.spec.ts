import { expect, test, type Page } from "@playwright/test";
import { anotherPhone, newEmail, newLink, newShop, payByCard, signInAsBuyer } from "./support";

test.use({ serviceWorkers: "block" });

// Two taps with nothing in between, faster than any finger, on a button found by its words.
const tapTwice = (page: Page, words: string) =>
  page.evaluate((text) => {
    const button = [...document.querySelectorAll("button")].find((one) => one.textContent?.includes(text) && one.checkVisibility())!;
    button.click();
    button.click();
  }, words);

test("Pay waits for the saved card to be on the screen, and two quick taps charge once", async ({ page, browser }, info) => {
  test.setTimeout(90_000);
  await newShop(page);
  const roll = await newLink(page, "Roll", "20");
  const buyer = await anotherPhone(browser, info);
  const sent: string[] = [];
  buyer.on("request", (request) => {
    const body = request.postData() ?? "";
    if (/mutation (ApproveOrder|PayAsGuest|TopUpWallet)/i.test(body)) sent.push(body);
  });

  // As a guest, with a new card.
  await buyer.goto(roll);
  await buyer.getByText("Fill in a test card").click();
  await buyer.getByRole("menuitem").first().click();
  await tapTwice(buyer, "Pay $20.00");
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  expect(sent).toHaveLength(1);

  await buyer.goto(roll);
  await buyer.getByRole("button", { name: /^jwallet balance/ }).click();
  await signInAsBuyer(buyer, newEmail("tapper"));
  await payByCard(buyer, "$20.00");
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  sent.length = 0;

  let arrive = () => {};
  const arrived = new Promise<void>((done) => (arrive = done));
  await buyer.route("**/graphql**", async (route) => {
    if (route.request().postData()?.includes("query SavedCards")) await arrived;
    await route.continue();
  });
  await buyer.goto(roll);
  const pay = buyer.getByRole("button", { name: "Pay $20.00" });
  await expect(buyer.getByRole("group", { name: "How would you like to pay?" })).toBeVisible();
  await expect(pay).toBeDisabled();
  await tapTwice(buyer, "Pay $20.00");
  arrive();
  await expect(buyer.getByText("•••• 4242")).toBeVisible();
  await expect(pay).toBeEnabled();
  expect(sent).toHaveLength(0);
  await tapTwice(buyer, "Pay $20.00");
  await expect(buyer.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
  expect(sent).toHaveLength(1);

  // Topping up with the same card.
  sent.length = 0;
  await buyer.goto("/wallet");
  await buyer.getByRole("button", { name: "Top up", exact: true }).click();
  const dialog = buyer.getByRole("dialog");
  await dialog.getByLabel(/Amount/).fill("30");
  await expect(dialog.getByRole("button", { name: "Top up $30.00" })).toBeEnabled();
  await tapTwice(buyer, "Top up $30.00");
  await expect(buyer.getByTestId("wallet-balance")).toContainText("$30.00");
  expect(sent).toHaveLength(1);

  // Three sales, whatever the taps.
  await page.goto("/dashboard/links");
  await expect(page.getByText("$60.00").filter({ visible: true }).first()).toBeVisible();
});
