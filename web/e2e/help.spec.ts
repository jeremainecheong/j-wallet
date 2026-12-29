import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable, newEmail } from "./support";

// The button in the newest email to this address with this subject.
async function linkIn(page: Page, address: string, subject: RegExp, button: string) {
  await expect(async () => {
    await page.goto(`/inbox?to=${encodeURIComponent(address)}`);
    await page.getByRole("button", { name: subject }).first().click({ timeout: 4_000 });
  }).toPass();
  return (await page.frameLocator("iframe").getByRole("link", { name: button }).getAttribute("href"))!;
}

test("a question reaches support, and the answer reaches the person who asked", async ({ page, browser }, info) => {
  const email = newEmail("asker");
  await page.goto("/help/contact?topic=payment");
  await page.getByLabel("Your email address").fill(email);
  await page.getByLabel("Your name (optional)").fill("Kim Tan");
  await page.getByLabel("What happened?").fill("I was charged twice for one coffee.");
  await page.getByRole("button", { name: "Send" }).click();
  await expect(page.getByRole("heading", { name: "We got it" })).toBeFocused();
  const reference = await page.getByText(/^H-[A-Z0-9]{6}$/).innerText();
  await page.goto(await linkIn(page, email, new RegExp(reference), "See or add to it"));
  await expect(page.getByText("I was charged twice for one coffee.")).toBeVisible();
  await expectUsable(page);

  const context = await browser.newContext(info.project.use);
  const staff = await context.newPage();
  await enterDemo(staff, "operator");
  await staff.goto("/help-desk");
  // Whoever waited longest comes first, so the newest may be on a later page.
  const row = staff.locator("main li", { hasText: reference }).getByRole("link");
  await expect(staff.locator("main li").first()).toBeVisible();
  while (!(await row.isVisible())) {
    const next = staff.getByRole("link", { name: "Next page" });
    const address = (await next.getAttribute("href"))!;
    await next.click();
    await staff.waitForURL((url) => url.href.endsWith(address));
    await expect(staff.locator("main li").first()).toBeVisible();
  }
  await row.click();
  await expect(staff.getByText("They opened the link we sent there, so it is theirs.")).toBeVisible();
  await staff.getByLabel("Note for staff").check();
  await staff.locator("#answer-body").fill("Looks like a repeated tap.");
  await staff.getByRole("button", { name: "Keep note" }).click();
  await expect(staff.getByText("Looks like a repeated tap.")).toBeVisible();
  await staff.getByLabel("Answer them").check();
  await staff.locator("#answer-body").fill("One of the two was never taken. It leaves your statement by Friday.");
  await staff.getByRole("button", { name: "Send answer" }).click();
  await expect(staff.getByRole("list").getByText("It leaves your statement by Friday.")).toBeVisible();
  await expectUsable(staff);

  await page.goto(await linkIn(page, email, /answer/i, "Reply"));
  await expect(page.getByText("It leaves your statement by Friday.")).toBeVisible();
  await expect(page.getByText("Looks like a repeated tap.")).toHaveCount(0);
  await page.getByLabel("Add to this").fill("Thank you!");
  await page.getByRole("button", { name: "Send" }).click();
  await expect(page.getByRole("list").getByText("Thank you!")).toBeVisible();

  await staff.reload();
  await expect(staff.getByText("Thank you!")).toBeVisible();
  await staff.getByRole("button", { name: "Close question" }).click();
  await expect(staff.getByText("Closed", { exact: true })).toBeVisible();
  await context.close();
});
