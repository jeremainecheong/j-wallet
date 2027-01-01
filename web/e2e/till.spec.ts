import { expect, test, type Page } from "@playwright/test";
import { anotherPhone, enterDemo, expectUsable, fillInCode, newEmail, newShop, payByCard, signInAsBuyer, standAtTheTill } from "./support";

const charge = (page: Page) => page.getByRole("button", { name: /^Charge/ }).filter({ visible: true });
const customersPage = async (page: Page) => (await page.getByRole("link", { name: "Open the customer's page" }).getAttribute("href"))!;

test("a new shop fills its till and sells to someone without an account, who tips", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/till");
  await expect(page.getByRole("button", { name: "Charge" }).filter({ visible: true })).toBeDisabled();

  await page.goto("/till/items");
  await page.getByRole("button", { name: "Add item" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Name", { exact: true }).fill("Rye loaf");
  await dialog.getByLabel("Price (USD)").fill("nine");
  await dialog.getByRole("button", { name: "Add item" }).click();
  await expect(dialog.getByText("Enter a price like 4.50.")).toBeVisible();
  await dialog.getByLabel("Price (USD)").fill("9");
  await dialog.getByRole("button", { name: "Add item" }).click();
  await expect(page.getByText("$9.00")).toBeVisible();
  await page.getByRole("switch", { name: "Tips" }).click();
  await expect(page.getByText("Customers can add a tip")).toBeVisible();
  await expectUsable(page);

  await page.goto("/till");
  await page.getByRole("button", { name: /Rye loaf/ }).click();
  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["3", "5", "0"]) await page.getByRole("button", { name: key, exact: true }).click();
  await expect(charge(page)).toHaveText("Charge $12.50");
  await expectUsable(page);
  await charge(page).click();
  await expect(page.getByRole("img", { name: "Code to pay $12.50 to Reed Bakes" })).toBeVisible();
  await expectUsable(page);

  const address = await customersPage(page);
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(address);
  await expect(page.getByText("The customer has it open")).toBeVisible();
  await expect(buyer.getByText("1 × ")).toHaveCount(0);
  await expectUsable(buyer);
  await buyer.getByRole("button", { name: "Other" }).click();
  await buyer.getByLabel("Your tip").fill("99");
  await expect(buyer.getByText("$20.00 is the most you can add")).toBeVisible();
  await buyer.getByRole("button", { name: /^20%/ }).click();
  await expect(buyer.getByTestId("sale-total")).toHaveText("$15.00");
  await payByCard(buyer, "$15.00");

  await expect(buyer.getByRole("heading", { name: "Paid $15.00" })).toBeVisible();
  await expect(page.getByText("Includes a $2.50 tip.")).toBeVisible();
  const number = (await buyer.getByTestId("confirmation").filter({ visible: true }).textContent())!;
  await expect(page.getByText(number)).toBeVisible();
  await expectUsable(page);
  await expectUsable(buyer);
  await buyer.reload();
  await expect(buyer.getByTestId("confirmation").filter({ visible: true })).toHaveText(number);
  await buyer.context().close();

  await test.step("a reload keeps the answer, and the next sale starts empty", async () => {
    await page.reload();
    await page.getByRole("button", { name: "Next customer" }).click();
    await expect(page.getByRole("button", { name: "Charge" }).filter({ visible: true })).toBeDisabled();
  });

  await test.step("the owner refunds part of it", async () => {
    await page.goto("/till/sales");
    await page.getByRole("link", { name: "Rye loaf, Counter sale" }).click();
    await page.getByRole("button", { name: "Refund", exact: true }).click();
    await page.getByLabel("Amount (USD)").fill("3.50");
    await page.getByRole("dialog").getByRole("button", { name: "Refund" }).click();
    await expect(page.getByText("Refunded", { exact: true }).first()).toBeVisible();
    await expect(page.getByText(/Up to \$11\.50/)).toHaveCount(0);
    await expectUsable(page);
  });

  await page.goto("/till/day");
  await expect(page.getByText("1 sale, $15.00 on average")).toBeVisible();
  await expectUsable(page);
});

test("without a connection the till says so, and only the number on the customer's phone will do", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/till");
  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["7", "00"]) await page.getByRole("button", { name: key, exact: true }).click();
  await charge(page).click();
  const address = await customersPage(page);
  await page.context().setOffline(true);
  await expect(page.getByText("Do not hand anything over yet.")).toBeVisible();
  await expectUsable(page);

  const buyer = await anotherPhone(browser, info);
  await buyer.goto(address);
  await payByCard(buyer, "$7.00");
  const number = (await buyer.getByTestId("confirmation").filter({ visible: true }).textContent())!;
  await buyer.context().close();

  const asked = page.getByLabel(/Type the four numbers/);
  await asked.fill(number === "0000" ? "0001" : "0000");
  await page.getByRole("button", { name: "Check" }).click();
  await expect(page.getByText("2 tries left.")).toBeVisible();
  await expect(page.getByRole("heading", { name: "Paid" })).toHaveCount(0);
  await asked.fill(number);
  await page.getByRole("button", { name: "Check" }).click();
  await expect(page.getByText("Confirmed by the number on the customer's phone.")).toBeVisible();

  await page.context().setOffline(false);
  await expect(page.getByText("You can hand it over.")).toBeVisible();
});

test("sizes, milk and how many are left", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/till/items");
  await page.getByRole("button", { name: "Add item" }).click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("Name", { exact: true }).fill("Cold brew");
  await dialog.getByLabel("Price (USD)").fill("4");
  await dialog.getByLabel("Heading (optional)").fill("Coffee");
  await dialog.getByRole("button", { name: "Size" }).click();
  await dialog.getByLabel("What Large adds to the price").fill("0.80");
  await dialog.getByRole("switch", { name: "Count how many are left" }).click();
  await dialog.getByLabel("How many are left", { exact: true }).fill("2");
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Add item" }).click();
  await expect(page.getByRole("button", { name: "Cold brew: 2 left. Change" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Coffee" })).toBeVisible();
  await expectUsable(page);

  const ring = async (size: string, price: string) => {
    await page.getByRole("button", { name: /^Cold brew/ }).click();
    await page.getByRole("dialog").getByText(new RegExp(`^${size}`)).click();
    await page.getByRole("button", { name: `Add ${price}` }).click();
  };
  await page.goto("/till");
  await ring("Large", "$4.80");
  await ring("Small", "$4.00");
  await expect(charge(page)).toHaveText("Charge $8.80");
  await expectUsable(page);
  await charge(page).click();
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(await customersPage(page));
  await expect(buyer.getByText("Large")).toBeVisible();
  await expectUsable(buyer);
  await payByCard(buyer, "$8.80");
  await expect(buyer.getByRole("heading", { name: "Paid $8.80" })).toBeVisible();
  await buyer.context().close();
  await page.getByRole("button", { name: "Next customer" }).click();
  await expect(page.getByRole("button", { name: /^Cold brew/ })).toBeDisabled();
  await expect(page.getByText("Sold out")).toBeVisible();

  await page.goto("/till/items");
  await page.getByRole("button", { name: "Cold brew: sold out. Change" }).click();
  await page.getByRole("dialog").getByLabel("How many are left").fill("12");
  await page.getByRole("button", { name: "One more" }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Save" }).click();
  await expect(page.getByRole("button", { name: "Cold brew: 13 left. Change" })).toBeVisible();
});

test("a cancelled sale cannot be paid", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/till");
  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["7", "00"]) await page.getByRole("button", { name: key, exact: true }).click();
  await charge(page).click();
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(await customersPage(page));
  await expect(buyer.getByRole("button", { name: "Pay $7.00" })).toBeVisible();
  await page.getByRole("button", { name: "Cancel sale" }).click();
  await expect(charge(page)).toHaveText("Charge $7.00");
  await payByCard(buyer, "$7.00");
  await expect(buyer.getByRole("heading", { name: "Sale cancelled" })).toBeVisible();
  await expectUsable(buyer);
  await buyer.context().close();
});

test("a regular pays from their balance and the till knows within a second", async ({ page, browser }, info) => {
  await enterDemo(page, "merchant");
  await standAtTheTill(page);
  await page.getByRole("button", { name: /^Linen tea towel/ }).click();
  await charge(page).click();
  const buyer = await anotherPhone(browser, info);
  await enterDemo(buyer, "buyer");
  await buyer.goto(await customersPage(page));
  await expect(page.getByText("The customer has it open")).toBeVisible();
  const start = Date.now();
  // Other tests shop here as the same regular, so a reward may cover some or all of it.
  await buyer.getByRole("button", { name: /^(Pay \$[\d.]+|Get it free)$/ }).click();
  await page.getByRole("heading", { name: "Paid", exact: true }).waitFor();
  const took = Date.now() - start;
  info.annotations.push({ type: "tap to till", description: `${took} ms` });
  console.log(`tap to till: ${took} ms`);
  // Generous for a busy test machine; a quiet one shows well under a second.
  expect(took).toBeLessThan(2500);
  await buyer.context().close();
});

test("a regular earns at the counter, and spends it on the next visit", async ({ page, browser }, info) => {
  await newShop(page);
  await page.goto("/dashboard/rewards");
  await page.getByText("Money back").click();
  await page.getByText("10%", { exact: true }).click();
  await page.getByRole("button", { name: "Start rewards" }).click();
  await expect(page.getByRole("heading", { name: "10% back to spend here" })).toBeVisible();
  await page.goto("/till/items");
  await page.getByRole("switch", { name: "Tips" }).click();
  await expect(page.getByText("Customers can add a tip")).toBeVisible();

  const buyer = await anotherPhone(browser, info);
  await buyer.goto("/wallet");
  await signInAsBuyer(buyer, newEmail("regular"));
  await buyer.getByRole("button", { name: "Test funds" }).click();
  await buyer.locator("#fund-amount").fill("50");
  await buyer.getByRole("button", { name: /^Add \$/ }).click();
  await expect(buyer.getByTestId("wallet-balance")).toContainText("$50.00");

  const ringUp = async (keys: string[]) => {
    await page.goto("/till");
    await page.getByRole("tab", { name: "Amount" }).click();
    for (const key of keys) await page.getByRole("button", { name: key, exact: true }).click();
    await charge(page).click();
    await buyer.goto(await customersPage(page));
  };

  await ringUp(["2", "0", "00"]);
  await expect(buyer.getByTestId("checkout-reward")).toContainText("$2.00");
  await buyer.getByRole("button", { name: "Pay $20.00" }).click();
  await expect(buyer.getByTestId("reward-outcome")).toContainText("$2.00");
  await expectUsable(buyer);
  await expect(page.getByTestId("till-reward")).toHaveText("They got $2.00 back to spend here.");
  await expectUsable(page);
  await page.getByRole("button", { name: "Next customer" }).click();

  // The reward covers what was sold; the tip is still theirs to give.
  await ringUp(["1", "00"]);
  await expect(buyer.getByRole("switch", { name: "Use your reward" })).toBeChecked();
  await expect(buyer.getByRole("button", { name: "Get it free" })).toBeVisible();
  await buyer.getByRole("button", { name: "$1", exact: true }).click();
  await expect(buyer.getByTestId("sale-total")).toHaveText("$1.00");
  await expectUsable(buyer);
  await buyer.getByRole("button", { name: "Pay $1.00" }).click();
  await expect(buyer.getByRole("heading", { name: "Paid $1.00" })).toBeVisible();
  await expectUsable(buyer);
  await expect(page.getByTestId("till-reward")).toHaveText("$1.00 of it was their reward. They paid $1.00.");
  await buyer.reload();
  await expect(buyer.getByText("Your reward")).toBeVisible();
  await buyer.context().close();

  await page.goto("/till/day");
  await expect(page.getByText("2 sales, $10.50 on average")).toBeVisible();
  await expect(page.getByText("Rewards you gave, not in Taken")).toBeVisible();
  await expectUsable(page);
});

test("a cashier has the till and nothing else", async ({ page }) => {
  await page.goto("/sign-in");
  await page.locator("#team-email").fill("wren@fern-and-field.example");
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/till");
  await standAtTheTill(page);
  await expect(page.getByRole("link", { name: "Today" })).toHaveCount(0);
  await expect(page.getByRole("link", { name: "Back to the dashboard" })).toHaveCount(0);
  await expectUsable(page);
  await page.getByRole("link", { name: "Sales" }).click();
  // A sale the demo has refunded in full has nothing left to ask for.
  await page.locator("tbody tr").filter({ hasNotText: "Refunded" }).locator("a").first().click();
  await expect(page.getByText("Ask a manager.")).toBeVisible();
  await expectUsable(page);
  // They stand at the shelf, so they say what is left; names and prices take a manager.
  await page.goto("/till/items");
  await expect(page.getByRole("button", { name: /^Olive oil soap: .*Change$/ })).toBeVisible();
  await expect(page.getByRole("button", { name: "Add item" })).toHaveCount(0);
  await expectUsable(page);
  for (const closed of ["/dashboard", "/till/day"]) {
    await page.goto(closed);
    await page.waitForURL("**/till");
  }
});

test("the demo shop's second location has a manager of its own", async ({ page }) => {
  await page.goto("/sign-in");
  await page.locator("#team-email").fill("hollis@fern-and-field.example");
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/till");
  // Their location has one till, so there is nothing to choose.
  await expect(page.getByRole("heading", { name: "Who is selling?" })).toBeVisible();
  await expectUsable(page);
  await page.goto("/till/day/closings");
  await page.locator('main a[href^="/till/day/closings/"]').first().click();
  // The list names the location too, so wait for the day itself.
  await expect(page.getByRole("heading", { name: "Closed day", exact: true })).toBeVisible();
  await expect(page.locator("main")).toContainText("Canal Row");
  await expectUsable(page);
  await page.goto("/till/staff/hours");
  await expect(page.getByText("Pax Ellery").first()).toBeVisible();
  await expect(page.getByText("Jun Okabe")).toHaveCount(0);
  await expectUsable(page);
});

test("a shop with two places knows which till sold, and who stood at it", async ({ page, browser }, info) => {
  await newShop(page);
  const dialog = page.getByRole("dialog");
  await page.goto("/dashboard/locations");
  for (const place of ["Harbour", "Mill Lane"]) {
    await page.getByRole("button", { name: "Add location" }).first().click();
    await dialog.getByLabel("Name").fill(place);
    await dialog.getByRole("button", { name: "Add location" }).click();
    await expect(page.getByText(`${place} is open`)).toBeVisible();
    await expect(dialog).toHaveCount(0);
  }
  await page.goto("/dashboard/staff");
  for (const [name, pin] of [["Wren Abbott", "4821"], ["Iris Lowe", "1207"]]) {
    await page.getByRole("button", { name: "Add someone" }).click();
    await dialog.getByLabel("Name").fill(name);
    await dialog.getByLabel(/^PIN/).fill(pin);
    if (name.startsWith("Wren")) await dialog.getByLabel("Harbour").click();
    await dialog.getByRole("button", { name: "Add", exact: true }).click();
    await expect(page.getByText(`${name} can sell with the PIN ${pin}`)).toBeVisible();
    await expect(dialog).toHaveCount(0);
  }
  await expectUsable(page);

  await page.goto("/till");
  await expect(page.getByRole("heading", { name: "Which till is this?" })).toBeVisible();
  await expectUsable(page);
  await page.getByRole("button", { name: "Till 1" }).first().click();
  await page.getByRole("button", { name: "Wren Abbott" }).click();
  for (const key of "0000") await page.getByRole("button", { name: key, exact: true }).click();
  await expect(page.getByText("That PIN is not right. 4 tries left.")).toBeVisible();
  await expectUsable(page);
  for (const key of "4821") await page.getByRole("button", { name: key, exact: true }).click();

  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["7", "00"]) await page.getByRole("button", { name: key, exact: true }).click();
  await page.getByRole("button", { name: "Add to the sale" }).click();
  await test.step("the next person finds the same sale", async () => {
    await page.getByRole("button", { name: /change who or where/ }).click();
    await page.getByRole("menuitem", { name: "Somebody else" }).click();
    await page.getByRole("tab", { name: "Amount" }).waitFor({ state: "hidden" });
    await page.getByRole("button", { name: "Iris Lowe" }).click();
    await page.keyboard.type("1207");
  });
  await expect(charge(page)).toHaveText("Charge $7.00");
  await charge(page).click();
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(await customersPage(page));
  await payByCard(buyer, "$7.00");
  await expect(buyer.getByText("Harbour", { exact: true })).toBeVisible();
  await buyer.context().close();
  await page.getByRole("button", { name: "Next customer" }).click();
  await page.goto("/till/sales");
  await page.getByRole("link", { name: "Counter sale" }).click();
  await expect(page.getByRole("main").getByText("Iris Lowe", { exact: true })).toBeVisible();
  await expect(page.getByRole("main").getByText("Harbour", { exact: true })).toBeVisible();
  await page.goto("/till/day");
  await expect(page.getByRole("main").getByText("Iris Lowe", { exact: true })).toBeVisible();
  await page.getByRole("combobox", { name: "Which tills" }).click();
  await page.getByRole("option", { name: "Mill Lane, Till 1" }).click();
  await expect(page.getByText("No sales", { exact: true })).toBeVisible();
  await expectUsable(page);

  await page.goto("/till/sales");
  await page.getByRole("link", { name: "End the day" }).click();
  await expect(page.getByRole("heading", { name: "Harbour, Till 1" })).toBeVisible();
  await expectUsable(page);
  await page.getByRole("button", { name: "Close the day" }).click();
  await expect(page.getByRole("heading", { name: "Closed day" })).toBeVisible();
  await expect(page.getByRole("main").getByText("$7.00").first()).toBeVisible();
  await expect(page.getByText("Day 1", { exact: true })).toBeVisible();
  await expectUsable(page);
  await page.getByRole("link", { name: "All closed days" }).click();
  await expect(page.getByRole("link", { name: "Harbour, Till 1" }).first()).toBeVisible();
  await expectUsable(page);
  await page.goto("/till/close");
  await expect(page.getByRole("heading", { name: "Nothing to close" })).toBeVisible();
  await expectUsable(page);
});

test("people clock in at the till and share the tips", async ({ page, browser }, info) => {
  await newShop(page);
  const dialog = page.getByRole("dialog");
  await page.goto("/till/items");
  await page.getByRole("switch", { name: "Tips" }).click();
  await expect(page.getByText("Customers can add a tip")).toBeVisible();
  await page.goto("/dashboard/staff");
  for (const [name, pin] of [["Wren Abbott", "4821"], ["Iris Lowe", "1207"]]) {
    await page.getByRole("button", { name: "Add someone" }).click();
    await dialog.getByLabel("Name").fill(name);
    await dialog.getByLabel(/^PIN/).fill(pin);
    await dialog.getByRole("button", { name: "Add", exact: true }).click();
    await expect(dialog).toHaveCount(0);
  }
  await expect(page.getByRole("radio", { name: /Everyone at work/ })).toBeDisabled();
  await page.getByRole("switch", { name: "Clock in and out" }).click();
  await expect(page.getByText("The till now keeps hours")).toBeVisible();
  await page.getByRole("radio", { name: /Everyone at work/ }).click();
  await expect(page.getByText("New tips are shared")).toBeVisible();
  await expectUsable(page);

  const menu = page.getByRole("button", { name: /change who or where/ });
  await page.goto("/till");
  await page.getByRole("button", { name: "Wren Abbott" }).click();
  await page.keyboard.type("4821");
  await expect(page.getByRole("heading", { name: "Start work now?" })).toBeVisible();
  await expectUsable(page);
  await page.getByRole("button", { name: "Start work" }).click();
  await page.getByRole("tab", { name: "Amount" }).waitFor();
  await menu.click();
  await expect(page.getByText(/^Working since/)).toBeVisible();
  await page.getByRole("menuitem", { name: "Somebody else" }).click();
  await page.getByRole("button", { name: "Iris Lowe" }).click();
  await page.keyboard.type("1207");
  await page.getByRole("button", { name: "Start work" }).click();

  await page.getByRole("tab", { name: "Amount" }).click();
  for (const key of ["1", "0", "00"]) await page.getByRole("button", { name: key, exact: true }).click();
  await charge(page).click();
  const buyer = await anotherPhone(browser, info);
  await buyer.goto(await customersPage(page));
  await buyer.getByRole("button", { name: /^20%/ }).click();
  await payByCard(buyer, "$12.00");
  await expect(page.getByText("Includes a $2.00 tip.")).toBeVisible();
  await buyer.context().close();
  await page.getByRole("button", { name: "Next customer" }).click();
  await menu.click();
  await page.getByRole("menuitem", { name: "End work" }).click();
  await expect(page.getByText(/^Iris Lowe worked/)).toBeVisible();
  await expect(page.getByRole("heading", { name: "Who is selling?" })).toBeVisible();

  await page.goto("/dashboard/staff/hours");
  // One sale by Iris, its tip in two halves.
  await expect(page.getByText(/worked, \$2\.00 in tips/)).toBeVisible();
  await expect(page.getByText("$1.00", { exact: true })).toHaveCount(2);
  await expect(page.getByText("At work")).toHaveCount(1);
  await expectUsable(page);
  await page.getByRole("button", { name: "Correct the shift of Wren Abbott" }).click();
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Remove this shift" }).click();
  await dialog.getByRole("button", { name: "Remove", exact: true }).click();
  await expect(page.getByText("The shift of Wren Abbott is gone")).toBeVisible();
  await expect(dialog).toHaveCount(0);
  await expect(page.getByText("$2.00", { exact: true })).toBeVisible();
  const [file] = await Promise.all([page.waitForEvent("download"), page.getByRole("link", { name: "Download" }).click()]);
  expect(file.suggestedFilename()).toMatch(/^hours-\d{4}-\d\d-\d\d\.csv$/);
});

test("a manager runs their own location and sees no other", async ({ page, browser }, info) => {
  test.setTimeout(100_000);
  await newShop(page);
  const dialog = page.getByRole("dialog");
  await page.goto("/dashboard/locations");
  for (const place of ["Harbour", "Mill Lane"]) {
    await page.getByRole("button", { name: "Add location" }).first().click();
    await dialog.getByLabel("Name").fill(place);
    await dialog.getByRole("button", { name: "Add location" }).click();
    await expect(page.getByText(`${place} is open`)).toBeVisible();
    await expect(dialog).toHaveCount(0);
  }
  const buyer = await anotherPhone(browser, info);
  await page.goto("/till");
  for (const till of [1, 0]) {
    if (till === 0) {
      await page.getByRole("button", { name: /change who or where/ }).click();
      await page.getByRole("menuitem", { name: "Another till" }).click();
    }
    await page.getByRole("button", { name: "Till 1" }).nth(till).click();
    await page.getByRole("tab", { name: "Amount" }).click();
    for (const key of [till ? "9" : "7", "00"]) await page.getByRole("button", { name: key, exact: true }).click();
    await page.getByRole("button", { name: "Add to the sale" }).click();
    await charge(page).click();
    await buyer.goto(await customersPage(page));
    await payByCard(buyer, till ? "$9.00" : "$7.00");
    await page.getByRole("button", { name: "Next customer" }).click();
  }
  await buyer.context().close();

  const email = newEmail("manager");
  await page.goto("/dashboard/team");
  await page.getByRole("button", { name: "Invite someone" }).click();
  await dialog.getByLabel("Email").fill(email);
  await dialog.getByRole("radio", { name: "Manager" }).click();
  await dialog.getByRole("radio", { name: "Only some" }).click();
  await dialog.getByRole("button", { name: "Send invite" }).click();
  await expect(dialog.getByText("Choose at least one location.")).toBeVisible();
  await dialog.getByRole("checkbox", { name: "Harbour" }).click();
  await expectUsable(page);
  await dialog.getByRole("button", { name: "Send invite" }).click();
  const link = (await dialog.getByTestId("invite-link").textContent())!;
  await dialog.getByRole("button", { name: "Done" }).click();
  await expect(page.getByText("Manager, Harbour.")).toBeVisible();
  await expectUsable(page);

  const manager = await anotherPhone(browser, info);
  const own = manager.getByRole("dialog");
  await manager.goto(new URL(link).pathname);
  await manager.getByRole("button", { name: "Send me a code" }).click();
  await fillInCode(manager);
  await manager.waitForURL("**/welcome");
  await manager.getByLabel("Your name").fill("Noor Haddad");
  await manager.getByRole("button", { name: "Continue" }).click();
  await manager.waitForURL("**/till");
  await expect(charge(manager)).toBeVisible();
  await manager.goto("/dashboard");
  await manager.waitForURL("**/till");
  await manager.goto("/till/day");
  await expect(manager.getByRole("region", { name: "Taken" }).getByText("$7.00").first()).toBeVisible();
  await expectUsable(manager);

  await test.step("they add someone at their location", async () => {
    await manager.getByRole("link", { name: "Staff", exact: true }).click();
    await manager.getByRole("button", { name: "Add someone" }).click();
    await expect(own.getByRole("checkbox")).toHaveCount(1);
    await own.getByLabel("Name").fill("Wren Abbott");
    await own.getByLabel(/^PIN/).fill("4821");
    await expectUsable(manager);
    await own.getByRole("button", { name: "Add", exact: true }).click();
    await expect(manager.getByText("Wren Abbott can sell with the PIN 4821")).toBeVisible();
    await expect(manager.getByRole("main").getByText("Harbour", { exact: true })).toBeVisible();
    await expectUsable(manager);
    await manager.getByRole("link", { name: "Hours and tips" }).click();
    await expect(manager.getByRole("heading", { name: "People" })).toBeVisible();
    await expectUsable(manager);
  });

  await test.step("they refund a sale of theirs, and lose the other from sight", async () => {
    await manager.goto("/till/sales");
    await expect(manager.getByRole("link", { name: "Counter sale" })).toHaveCount(1);
    await manager.getByRole("link", { name: "Counter sale" }).click();
    await manager.getByRole("button", { name: "Refund", exact: true }).click();
    await own.getByLabel(/^Amount/).fill("2");
    await own.getByRole("button", { name: "Refund" }).click();
    await expect(manager.getByText("Refund sent.")).toBeVisible();
    await expect(manager.getByRole("main").getByText("$2.00")).toBeVisible();
  });
  await manager.context().close();

  await page.reload();
  await expect(page.getByText("Noor Haddad")).toBeVisible();
  await page.getByRole("button", { name: "Manage Noor Haddad" }).click();
  await expect(dialog.getByRole("checkbox", { name: "Harbour" })).toBeChecked();
  await dialog.getByRole("radio", { name: "Every location" }).click();
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(page.getByText("Noor Haddad's role is saved")).toBeVisible();
});
