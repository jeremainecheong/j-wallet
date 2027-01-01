import { expect, test, type Page } from "@playwright/test";
import { anotherPhone, enterDemo, expectUsable, newShop, payByCard } from "./support";

const saved = (page: Page) => expect(page.getByText("Saved", { exact: true }).first()).toBeVisible();

// A shop that sells one thing and is open around the clock, so the time of day never matters.
async function openStore(page: Page): Promise<string> {
  await newShop(page);
  await page.goto("/till/items");
  await page.getByRole("button", { name: "Add item" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Name", { exact: true }).fill("Rye loaf");
  await dialog.getByLabel("Price (USD)").fill("9");
  await dialog.getByRole("button", { name: "Add item" }).click();
  await expect(page.getByText("$9.00")).toBeVisible();

  await page.goto("/dashboard/store");
  await expect(page.getByText("1 item for sale online")).toBeVisible();
  await page.getByLabel("Address", { exact: true }).fill("9 Quay Street");
  await page.getByRole("switch", { name: "Open on Monday" }).click();
  await page.getByLabel("Monday opens").fill("00:00");
  await page.getByLabel("Monday closes").fill("00:00");
  for (const day of ["Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]) await page.getByRole("switch", { name: `Open on ${day}` }).click();
  await expect(page.getByLabel("Sunday closes")).toHaveValue("00:00");
  await page.getByLabel("Minutes an order takes").fill("lots");
  await expectUsable(page);
  await page.getByLabel("Minutes an order takes").fill("5");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await saved(page);
  await page.getByRole("button", { name: "Open the store" }).click();
  await expect(page.getByRole("heading", { name: "Your store is open" })).toBeVisible();
  await expectUsable(page);
  return (await page.getByRole("link", { name: "See it" }).getAttribute("href"))!;
}

test("a new shop opens its store, and someone without an account orders ahead and picks up", async ({ page, browser }, info) => {
  test.slow();
  const address = await openStore(page);
  const buyer = await anotherPhone(browser, info);

  await test.step("choose, pick a time and pay", async () => {
    const goOn = async () => {
      await buyer.getByRole("button", { name: /2 items/ }).click();
      await buyer.getByRole("link", { name: "Choose a pickup time" }).filter({ visible: true }).click();
      await expect(buyer.getByRole("heading", { name: "When do you want it?" })).toBeVisible();
    };
    const note = buyer.getByLabel("Note for the shop (optional)").filter({ visible: true });
    await buyer.goto(address);
    await expectUsable(buyer);
    await buyer.getByRole("button", { name: /^Rye loaf/ }).click();
    await buyer.getByRole("button", { name: "One Rye loaf more" }).click();
    await expectUsable(buyer);
    await buyer.getByRole("button", { name: /^Add/ }).click();
    await goOn();
    await expectUsable(buyer);
    await note.fill("In slices, please");
    await buyer.getByRole("link", { name: "Change your basket" }).click();
    await goOn();
    await expect(note).toHaveValue("In slices, please");
    await buyer.getByLabel("Name to call").filter({ visible: true }).fill("June");
    await buyer.getByRole("button", { name: /\$18\.00/ }).click();
    await payByCard(buyer, "$18.00");
    await buyer.getByRole("link", { name: "Follow your order" }).click();
    await expect(buyer.getByTestId("order-state")).toHaveText("Reed Bakes has your order");
    await expectUsable(buyer);
  });
  const number = (await buyer.getByTestId("pickup-number").textContent())!.trim();

  await test.step("staff make it, and the customer sees each step", async () => {
    await page.goto("/till/orders");
    const ticket = page.getByTestId(`ticket-${number}`);
    await expect(ticket).toContainText("June");
    await expect(ticket).toContainText("Rye loaf");
    await expectUsable(page);
    await ticket.getByRole("button", { name: "Start" }).click();
    await expect(buyer.getByTestId("order-state")).toHaveText("They are making it", { timeout: 15_000 });
    await ticket.getByRole("button", { name: "Ready" }).click();
    await expect(buyer.getByTestId("order-state")).toHaveText("Ready for you", { timeout: 15_000 });
    await expectUsable(buyer);
    await ticket.getByRole("button", { name: "Hand over" }).click();
    await expect(ticket).toHaveCount(0);
    await expect(buyer.getByTestId("order-state")).toHaveText("Enjoy it", { timeout: 15_000 });
  });

  await test.step("it counts as a sale like any other", async () => {
    await page.goto("/dashboard");
    await expect(page.getByText(/Rye loaf/).first()).toBeVisible();
  });
  await buyer.context().close();
});

test("the shop cannot make an order, so the customer gets their money back", async ({ page, browser }, info) => {
  test.slow();
  const address = await openStore(page);
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(address);
  await buyer.getByRole("button", { name: /^Rye loaf/ }).click();
  await buyer.getByRole("button", { name: /^Add/ }).click();
  await buyer.goto(`${address}/checkout`);
  await buyer.getByLabel("Name to call").filter({ visible: true }).fill("Gus");
  await buyer.getByRole("button", { name: /\$9\.00/ }).click();
  await payByCard(buyer, "$9.00");
  await buyer.getByRole("link", { name: "Follow your order" }).click();
  await expect(buyer.getByTestId("order-state")).toHaveText("Reed Bakes has your order");
  const number = (await buyer.getByTestId("pickup-number").textContent())!.trim();

  await page.goto("/till/orders");
  await page.getByRole("button", { name: `More for ${number}` }).click();
  await page.getByRole("menuitem", { name: /Cancel/ }).click();
  await page.getByRole("dialog").getByRole("button", { name: /refund/i }).click();
  await expect(page.getByTestId(`ticket-${number}`)).toHaveCount(0);
  await expect(buyer.getByTestId("order-state")).toHaveText("Order cancelled", { timeout: 15_000 });
  await expectUsable(buyer);

  await test.step("and pausing takes no more", async () => {
    await page.getByRole("button", { name: "Pause new orders" }).click();
    await page.getByRole("menuitem").first().click();
    await expect(page.getByRole("button", { name: "Take orders again" })).toBeVisible();
    await buyer.goto(address);
    await expect(buyer.getByTestId("pickup-text").filter({ visible: true })).toContainText("no new orders");
    await expectUsable(buyer);
  });
  await buyer.context().close();
});

test("Ines orders from a shop she likes", async ({ page }) => {
  await enterDemo(page, "buyer");
  await page.goto("/s/fern-and-field");
  await expect(page.getByRole("heading", { level: 1 })).toHaveText("Fern & Field");
  await expectUsable(page);
  await page.goto("/s/fern-and-field/poster");
  await expect(page.locator("h1:visible")).toHaveCount(1);
});
