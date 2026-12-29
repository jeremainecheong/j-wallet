import { expect, test, type FrameLocator, type Page } from "@playwright/test";
import { enterDemo } from "./support";

// The plugin in a real WooCommerce shop, paid through the real checkout. Needs the demo and
// `integrations/woocommerce/test/shop.sh up`; `make test-woocommerce` runs it.
const SHOP = process.env.WOOCOMMERCE_URL!;
test.describe.configure({ mode: "serial" });

const API = "http://localhost:3001";
let key = "";

const popUp = (page: Page) => page.frameLocator('iframe[title="Checkout"]');

async function settings(page: Page, change: (page: Page) => Promise<unknown>) {
  await page.goto(`${SHOP}/wp-admin/admin.php?page=wc-settings&tab=checkout&section=jwallet`);
  await change(page);
  await page.getByRole("button", { name: "Save changes" }).click();
  await expect(page.getByText("Your settings have been saved.")).toBeVisible();
}

async function asStaff(page: Page) {
  await page.goto(`${SHOP}/wp-login.php`);
  await page.getByLabel("Username or Email Address").fill("admin");
  await page.getByLabel("Password", { exact: true }).fill("local-admin");
  await page.getByRole("button", { name: "Log In" }).click();
  await page.waitForURL(/wp-admin/);
  // WooCommerce covers the page to celebrate a shop's first order.
  const cheer = page.getByRole("button", { name: "Don't show again" });
  await page.addLocatorHandler(cheer, () => cheer.click());
}

const orderPage = (id: string) => `${SHOP}/wp-admin/admin.php?page=wc-orders&action=edit&id=${id}`;

async function payByCard(where: Page | FrameLocator, card: string | RegExp, amount: string) {
  await where.getByText("Fill in a test card").click();
  await where.getByRole("menuitem", { name: card }).first().click();
  await where.getByRole("button", { name: `Pay ${amount}` }).click();
}

test("a WooCommerce shop connects with one key", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/api-keys");
  await page.getByRole("button", { name: "New key" }).click();
  await page.getByLabel("Where will you use it?").fill("WooCommerce");
  await page.getByRole("button", { name: "Create key" }).click();
  key = (await page.getByText(/^sk_test_\w+$/).textContent())!;

  await asStaff(page);
  await settings(page, async () => {
    await page.getByLabel("Offer jwallet at checkout").check();
    await page.getByLabel("Show it to every visitor").check();
    await page.getByLabel("Test key").fill(key);
    await page.getByLabel("Checkout", { exact: true }).selectOption("popup");
  });
  await expect(page.getByText(/^Connected\./)).toBeVisible();
});

test("a buyer pays over the shop, and staff give some back", async ({ page, browser }, info) => {
  const buyer = await (await browser.newContext(info.project.use)).newPage();
  let id = "";
  await test.step("the classic checkout", async () => {
    await buyer.goto(`${SHOP}/product/linen-apron/`);
    await buyer.getByRole("button", { name: "Add to cart" }).first().click();
    await buyer.goto(`${SHOP}/classic-checkout/`);
    for (const [name, value] of Object.entries({ first_name: "Noor", last_name: "Haddad", address_1: "12 Elm St", city: "New York", postcode: "10001", phone: "2125550100", email: "noor@example.com" }))
      await buyer.locator(`#billing_${name}`).fill(value);
    await expect(buyer.getByText("Test mode: nobody is charged.")).toBeVisible();
    await buyer.getByRole("button", { name: "Continue to payment" }).click();
    await payByCard(popUp(buyer), /^Declined/, "$48.00");
    await expect(popUp(buyer).getByText("Payment not completed")).toBeVisible();
    await popUp(buyer).getByRole("button", { name: "Add a code or gift card" }).click();
    await popUp(buyer).getByLabel("Code or gift card").fill("BEANS5");
    await popUp(buyer).getByRole("button", { name: "Apply" }).click();
    await payByCard(popUp(buyer), /./, "$43.00");
    await buyer.waitForURL(/order-received\/\d+/);
    await expect(buyer.getByText(/thank you/i).first()).toBeVisible();
    id = buyer.url().match(/order-received\/(\d+)/)![1];
  });

  await asStaff(page);
  await page.goto(orderPage(id));
  await expect(page.locator("#order_status")).toHaveValue("wc-processing");

  await test.step("a refund from WooCommerce", async () => {
    page.on("dialog", (dialog) => dialog.accept());
    await page.getByRole("button", { name: "Refund", exact: true }).click();
    await page.locator("#refund_amount").fill("8.00");
    await page.keyboard.press("Tab");
    await page.getByRole("button", { name: /^Refund .*8\.00.* via/ }).click();
    await expect(page.getByText("Code BEANS5")).toBeVisible();
    await expect(page.getByText(/^jwallet is sending 8\.00 USD back/)).toBeVisible();
  });

  await test.step("a refund from jwallet", async () => {
    const auth = { Authorization: `Bearer ${key}` };
    const { data } = await (await page.request.get(`${API}/v1/orders?limit=10`, { headers: auth })).json();
    const order = data.find((o: { merchant_reference: string }) => o.merchant_reference === `Order ${id}`);
    expect(order.amount_refunded).toBe(800);
    expect((await page.request.post(`${API}/v1/orders/${order.id}/refunds`, { headers: auth, data: { amount: 1200 } })).ok()).toBe(true);
    await expect(async () => {
      await page.goto(orderPage(id));
      await expect(page.getByText("Refunded in the jwallet dashboard")).toBeVisible({ timeout: 1000 });
      await expect(page.locator(".total.refunded-total").first()).toContainText("20.00", { timeout: 1000 });
    }).toPass();
  });
});

test("a buyer pays on our page and comes back to the shop", async ({ page, browser }, info) => {
  await asStaff(page);
  await settings(page, () => page.getByLabel("Checkout", { exact: true }).selectOption("page"));
  await expect(page.getByText(/Last message from jwallet/)).toBeVisible();

  const buyer = await (await browser.newContext(info.project.use)).newPage();
  await buyer.goto(`${SHOP}/product/beeswax-thread/`);
  await buyer.getByRole("button", { name: "Add to cart" }).first().click();
  await buyer.goto(`${SHOP}/checkout/`);
  await buyer.getByLabel("Email address").fill("noor@example.com");
  for (const [label, value] of Object.entries({ "First name": "Noor", "Last name": "Haddad", Address: "12 Elm St", City: "New York", "ZIP Code": "10001" }))
    await buyer.getByRole("textbox", { name: label, exact: true }).fill(value);
  await expect(buyer.getByText("Card or jwallet")).toBeVisible();
  await buyer.getByRole("button", { name: "Continue to payment" }).click();
  await buyer.waitForURL(/\/checkout\/[\w-]{36}/);
  await payByCard(buyer, /./, "$6.25");
  await buyer.getByRole("link", { name: /back|continue|return/i }).first().click();
  await buyer.waitForURL(/order-received\/\d+/);
  await page.goto(orderPage(buyer.url().match(/order-received\/(\d+)/)![1]));
  await expect(page.locator("#order_status")).toHaveValue("wc-processing");
});
