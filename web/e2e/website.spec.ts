import { createServer, type Server } from "node:http";
import type { AddressInfo } from "node:net";
import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

// Somebody else's website: another address, and a policy that allows our address and nothing inline.
async function serve(home: string, code: string): Promise<{ server: Server; url: string }> {
  const server = createServer((_request, response) => {
    response.setHeader("content-type", "text/html");
    response.setHeader("content-security-policy", `default-src 'none'; script-src ${home}; frame-src ${home}; connect-src ${home}`);
    response.end(`<!doctype html><html lang="en"><meta name="viewport" content="width=device-width"><title>A shop</title>
      <main><h1>A shop</h1><script async src="${home}/embed/v1.js"></script>
      <jwallet-button link="${code}" success-url="/thanks"><a href="${home}/pay/${code}">Buy it</a></jwallet-button></main></html>`);
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  return { server, url: `http://127.0.0.1:${(server.address() as AddressInfo).port}/` };
}

const checkout = (page: Page) => page.frameLocator('iframe[title="Checkout"]');

async function linkFor(page: Page, what: string): Promise<string> {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/links");
  await page.getByRole("link", { name: what }).click();
  await page.getByRole("link", { name: "Add to your website" }).click();
  const snippet = await page.getByTestId("snippet").textContent();
  return snippet!.match(/link="(\w+)"/)![1];
}

test("a shop sells from its own website", async ({ page, browser, baseURL }, info) => {
  const code = await linkFor(page, "Market stall: flowers");
  await expectUsable(page);

  await test.step("the button in the dashboard is the real one", async () => {
    await page.getByRole("button", { name: "Buy for $6.50" }).click();
    await expect(checkout(page).getByRole("button", { name: "Pay $6.50" })).toBeVisible();
    await page.keyboard.press("Escape");
    await expect(checkout(page).getByRole("button", { name: "Pay $6.50" })).toBeHidden();
  });

  const { server, url } = await serve(baseURL!, code);
  const other = await browser.newContext(info.project.use);
  const buyer = await other.newPage();
  try {
    await test.step("a card that is declined, then one that pays", async () => {
      await buyer.goto(url);
      await buyer.getByRole("button", { name: "Buy it" }).click();
      const frame = checkout(buyer);
      await expect(frame.getByRole("button", { name: "Pay $6.50" })).toBeVisible();
      await expectUsable(buyer);
      await frame.getByText("Fill in a test card").click();
      await frame.getByRole("menuitem", { name: /^Declined/ }).click();
      await frame.getByRole("button", { name: "Pay $6.50" }).click();
      await expect(frame.getByText("Payment not completed")).toBeVisible();
      await frame.getByText("Fill in a test card").click();
      await frame.getByRole("menuitem").first().click();
      await frame.getByRole("button", { name: "Pay $6.50" }).click();
      await expect(frame.getByRole("heading", { name: /^Paid \$/ })).toBeVisible();
      await frame.getByRole("button", { name: "Done" }).click();
      await buyer.waitForURL(/\/thanks\?order_id=[\w-]+$/);
    });

    await test.step("the bank's question fits the window", async () => {
      await buyer.goto(url);
      await buyer.getByRole("button", { name: "Buy it" }).click();
      const frame = checkout(buyer);
      await frame.getByText("Fill in a test card").click();
      await frame.getByRole("menuitem", { name: /bank/i }).first().click();
      await frame.getByRole("button", { name: "Pay $6.50" }).click();
      const no = frame.getByRole("button", { name: "Decline" });
      await expect(no).toBeInViewport({ ratio: 1 });
      await no.click();
      await expect(frame.getByText("Payment not completed")).toBeVisible();
    });

    await test.step("a balance is spent in a window of ours, and the page notices", async () => {
      await enterDemo(buyer, "buyer");
      await buyer.goto(url);
      await buyer.getByRole("button", { name: "Buy it" }).click();
      const opened = buyer.waitForEvent("popup");
      await checkout(buyer).getByRole("button", { name: "Pay with your jwallet balance" }).click();
      const ours = await opened;
      // Or their free visit, when this is the one.
      await ours.getByRole("button", { name: /^(Pay \$[\d.]+|Get it free)$/ }).click();
      const paid = { name: /^Paid \$|^This one was on them\.$/ };
      await expect(ours.getByRole("heading", paid)).toBeVisible();
      await expect(checkout(buyer).getByRole("heading", paid)).toBeVisible();
    });
  } finally {
    await other.close();
    server.close();
  }
});

test("only the checkout made for it can be put inside another page", async ({ request }) => {
  const policy = async (path: string) => (await request.get(path)).headers();
  expect((await policy("/embed/pay/none"))["content-security-policy"]).toContain("frame-ancestors *");
  for (const path of ["/wallet", "/checkout/none", "/pay/none", "/dashboard/website", "/embed"]) {
    const headers = await policy(path);
    expect(headers["content-security-policy"], path).toContain("frame-ancestors 'none'");
    expect(headers["x-frame-options"], path).toBe("DENY");
  }
});

test("the example website sells", async ({ page }) => {
  await page.goto("/demo/website");
  await expectUsable(page);
  // What has a number of places never runs out of them while somebody looks.
  for (const name of ["Book a place", "Buy the box"]) await expect(page.getByRole("button", { name })).toBeEnabled();
  await page.getByRole("button", { name: "Give to the fund" }).click();
  await expect(checkout(page).getByRole("button", { name: /Pay/ }).first()).toBeVisible();
});
