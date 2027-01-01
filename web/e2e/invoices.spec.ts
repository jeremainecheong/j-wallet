import { expect, test, type Page } from "@playwright/test";
import { expectUsable, fillInCode, newEmail } from "./support";

async function openShop(page: Page) {
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("invoices"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await page.getByLabel("Your name").fill("Noor Hale");
  await page.getByLabel("Business name").fill("Hale Gardens");
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");
}

async function fillIn(page: Page, lines: [string, string, string][]) {
  await page.getByLabel("Name", { exact: true }).filter({ visible: true }).fill("Ada Lowe");
  for (const [index, [name, quantity, price]] of lines.entries()) {
    if (index > 0) await page.getByRole("button", { name: "Add a line" }).click();
    const line = page.getByRole("listitem", { name: `Line ${index + 1}` });
    await line.getByLabel("Description").fill(name);
    await line.getByLabel("Quantity").fill(quantity);
    await line.getByLabel("Price each").fill(price);
  }
}

// Sends what the editor holds and returns the customer's address for it.
async function share(page: Page, kind: "invoice" | "quote") {
  await page.getByRole("button", { name: `Send ${kind}` }).click();
  await page.getByRole("dialog").getByRole("button", { name: "Get a link to share" }).click();
  await expect(page.getByRole("dialog")).toHaveCount(0);
  const shown = (await page.locator("main code").first().innerText()).trim();
  return new URL(shown.slice(shown.indexOf("/i/")), page.url()).href;
}

async function payByCard(page: Page) {
  await page.getByText("Fill in a test card").click();
  await page.getByRole("menuitem").first().click();
  await page.getByRole("button", { name: /^Pay \$/ }).click();
  await expect(page.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
}

test("a shop sends an invoice and is paid a deposit, a part and the rest", async ({ page, browser }, info) => {
  await openShop(page);
  await page.goto("/dashboard/invoices");
  await expectUsable(page);
  await page.goto("/dashboard/invoices/new");

  await test.step("what is missing is pointed at", async () => {
    await page.getByRole("button", { name: "Send invoice" }).click();
    await expect(page.locator("#invoice-problem")).toBeVisible();
    await expect(page.getByLabel("Name", { exact: true })).toBeFocused();
  });
  await fillIn(page, [["Garden design", "2.5", "80"], ["Planting", "1", "100.00"]]);
  await page.getByText("Ask for a deposit first").click();
  await page.getByLabel("Deposit (USD)").fill("100");
  await page.getByText("Let them pay in parts").click();
  await expect(page.getByText("Saved as a draft")).toBeVisible();
  await expect(page.getByLabel("Preview").getByText("$300.00").first()).toBeVisible();
  await expectUsable(page);
  const link = await share(page, "invoice");
  await expect(page.getByText("INV-0001").locator("visible=true").first()).toBeVisible();
  await expectUsable(page);

  const other = await browser.newContext(info.project.use);
  const customer = await other.newPage();
  await customer.goto(link);
  await expect(customer.getByText("Hale Gardens").first()).toBeVisible();
  await expectUsable(customer);
  const pdf = await customer.request.get(`${link}/pdf`);
  expect(pdf.headers()["content-type"]).toContain("application/pdf");
  expect((await pdf.body()).subarray(0, 5).toString()).toBe("%PDF-");

  await customer.getByRole("button", { name: "Pay $100.00" }).click();
  await payByCard(customer);
  await customer.goto(link);
  await customer.getByText("Another amount").click();
  await customer.getByLabel("Amount (USD)").fill("50");
  await customer.getByRole("button", { name: "Pay $50.00" }).click();
  await payByCard(customer);
  await customer.goto(link);
  await customer.getByRole("button", { name: "Pay $150.00" }).click();
  await payByCard(customer);
  await customer.goto(link);
  await expect(customer.getByText("Paid").first()).toBeVisible();
  await expectUsable(customer);
  await other.close();

  await page.reload();
  await expect(page.getByText("Paid", { exact: true }).first()).toBeVisible();
  await expectUsable(page);
  await page.goto("/dashboard/invoices");
  await expect(page.getByText("INV-0001").locator("visible=true")).toBeVisible();
  await expectUsable(page);
});

test("a customer accepts a quote and gets the invoice", async ({ page, browser }, info) => {
  await openShop(page);
  await page.goto("/dashboard/invoices/new?kind=quote");
  await fillIn(page, [["Garden redesign", "1", "950"]]);
  const link = await share(page, "quote");
  await expect(page.getByText("QUO-0001").locator("visible=true").first()).toBeVisible();

  const other = await browser.newContext(info.project.use);
  const customer = await other.newPage();
  await customer.goto(link);
  await expectUsable(customer);
  await customer.getByLabel("Your name").fill("Ada Lowe");
  await customer.getByRole("button", { name: "Accept quote" }).click();
  await customer.waitForURL((url) => url.href !== link);
  await expect(customer.getByRole("button", { name: "Pay $950.00" })).toBeVisible();
  await other.close();

  await page.reload();
  await expect(page.getByText("Accepted").first()).toBeVisible();
  await expectUsable(page);
});

test("what is typed into an invoice stays, and the next invoice is an empty one", async ({ page }) => {
  await openShop(page);
  const seen = { visible: true };
  const note = page.getByLabel("Note", { exact: true }).filter(seen);
  const name = page.getByLabel("Name", { exact: true }).filter(seen);
  const list = page.getByRole("link", { name: "Invoices", exact: true }).filter(seen);
  await page.goto("/dashboard/invoices");
  await page.getByRole("link", { name: "New invoice" }).filter(seen).first().click();
  await fillIn(page, [["Garden design", "1", "80"]]);
  await page.waitForURL("**/new?draft=*");

  await test.step("also when the page is read again in between, as it is with every sale", async () => {
    await note.pressSequentially("Water it ");
    await page.evaluate(() => (window as unknown as { next: { router: { refresh(): void } } }).next.router.refresh());
    await note.pressSequentially("twice a week", { delay: 60 });
    await expect(note).toHaveValue("Water it twice a week");
    await expect(note).toBeFocused();
  });

  await test.step("and when somebody leaves in the middle of a word", async () => {
    await note.pressSequentially(" until May");
    await page.locator("main").and(page.locator(":visible")).getByRole("link", { name: "Invoices", exact: true }).click();
    await page.getByRole("link", { name: /Ada Lowe/ }).filter(seen).first().click();
    await expect(note).toHaveValue("Water it twice a week until May");
  });

  await list.first().click();
  await page.getByRole("link", { name: "New invoice" }).filter(seen).first().click();
  await expect(name).toHaveValue("");

  await test.step("a deleted one does not come back", async () => {
    await fillIn(page, [["Planting", "1", "20"]]);
    await page.getByRole("button", { name: "Delete draft" }).filter(seen).click();
    await expect(page.getByText("Draft deleted")).toBeVisible();
    await page.waitForURL("**/dashboard/invoices");
    await page.goBack();
    await expect(page.getByRole("button", { name: "Delete draft" }).filter(seen)).toHaveCount(0);
  });
});
