import { readFile } from "node:fs/promises";
import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable } from "./support";

const minor = (text: string) => Math.round(Number(text.replace(/[^0-9.-]/g, "")) * 100);

async function choose(page: Page, label: string, option: string) {
  await page.getByRole("combobox", { name: label }).click();
  await page.getByRole("option", { name: option, exact: true }).click();
}

const download = async (page: Page, press: () => Promise<void>) => {
  const [file] = await Promise.all([page.waitForEvent("download"), press()]);
  return (await readFile(await file.path(), "utf8")).trim().split("\r\n").map((line) => line.split(/,(?=(?:[^"]*"[^"]*")*[^"]*$)/));
};

test("a month adds up, from the statement to the tax and the books", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/reports");
  const tabs = page.getByRole("navigation", { name: "Reports" });

  let closing = 0;
  await test.step("the statement runs from what was held to what is held", async () => {
    await tabs.getByRole("link", { name: "Statements" }).click();
    const sheet = page.getByTestId("statement");
    await expect(sheet).toBeVisible();
    const amounts = (await sheet.locator("tbody td").allTextContents()).map(minor);
    closing = amounts.pop()!;
    expect(amounts.reduce((sum, amount) => sum + amount, 0)).toBe(closing);
    await expectUsable(page);
    const month = page.getByRole("group", { name: "Which month" });
    await month.getByRole("link").last().click();
    await expect(page.getByText("is not over yet")).toBeVisible();
    // The next month starts with what this one left.
    await expect.poll(async () => minor((await sheet.locator("tbody td").first().textContent())!)).toBe(closing);
  });

  await test.step("the tax to pay is what the rates add up to", async () => {
    await tabs.getByRole("link", { name: "Sales tax" }).click();
    const due = page.getByTestId("tax-due");
    await expect(due).toBeVisible();
    const rates = (await page.getByRole("table").locator("tbody tr td:last-child").allTextContents()).map(minor);
    expect(rates.reduce((sum, amount) => sum + amount, 0)).toBe(minor((await due.textContent())!));
    await expectUsable(page);
  });

  await test.step("the books balance, for both programs", async () => {
    await tabs.getByRole("link", { name: "Accounting" }).click();
    await expect(page.getByText("Your accounts in Xero")).toBeVisible();
    await expectUsable(page);
    const [heading, ...entries] = await download(page, () => page.getByRole("link", { name: /^(Download the file|\w+ \d+ to)/ }).first().click());
    expect(entries.reduce((total, row) => total + minor(row[heading.indexOf("*Amount")]), 0)).toBe(0);
    await page.getByRole("link", { name: "QuickBooks" }).click();
    await expect(page.getByText("Your accounts in QuickBooks")).toBeVisible();
    await page.getByRole("link", { name: "Make it one for the month" }).click();
    await expect(page.getByText("One entry for the whole month")).toBeVisible();
    const rows = await download(page, () => page.getByRole("link", { name: "Download the file" }).click());
    const sum = (heading: string) => rows.slice(1).reduce((total, row) => total + minor(row[rows[0].indexOf(heading)] || "0"), 0);
    expect(sum("Debits")).toBeGreaterThan(0);
    expect(sum("Debits")).toBe(sum("Credits"));
  });
});

test("a shop reads its sales, compares them, and takes them along as a spreadsheet", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/reports?period=last-month");
  await expect(page.getByRole("region", { name: "Sales" })).toContainText("the month before");
  await expectUsable(page);

  const keep = page.getByTestId("keep");
  await test.step("the costs lead from the sales to what is kept", async () => {
    const amounts = (await keep.locator("tbody tr td:nth-child(2)").allTextContents()).map(minor);
    const kept = amounts.pop()!;
    expect(kept).toBeGreaterThan(0);
    expect(amounts.reduce((sum, amount) => sum + amount, 0)).toBe(kept);
  });

  await test.step("the files say the same as the page", async () => {
    const kept = minor((await keep.locator("tbody tr").last().locator("td").first().textContent())!);
    const save = async (name: string) => {
      await page.getByRole("button", { name: "Download" }).click();
      const [file] = await Promise.all([page.waitForEvent("download"), page.getByRole("menuitem", { name }).click()]);
      return (await readFile(await file.path(), "utf8")).trim().split("\r\n").map((line) => line.split(","));
    };
    const days = await save("Sales by day");
    expect(minor(days.at(-1)![days[0].indexOf("You keep")])).toBe(kept);
    const all = await save("Every transaction");
    const [what, net] = [all[0].indexOf("What"), all[0].indexOf("Net")];
    const sum = all.slice(1).filter((row) => !row[what].startsWith("Payout")).reduce((total, row) => total + minor(row[net]), 0);
    expect(sum).toBe(kept);
  });

  await test.step("the choices are kept in the address", async () => {
    await choose(page, "Sold through", "Till");
    await page.waitForURL(/channel=TILL/);
    await choose(page, "Period", "Yesterday");
    await page.waitForURL(/period=yesterday/);
    await choose(page, "Period", "Choose days");
    await expect(page.getByLabel("First day")).toBeVisible();
    await expectUsable(page);
    await choose(page, "Period", "Last 30 days");
    await expect(page).toHaveURL(/reports\?channel=TILL$/);
  });
});

test("an owner chooses what comes by email, and the email leads back", async ({ page }, info) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/reports?emails=1");
  const dialog = page.getByRole("dialog", { name: "Sales by email" });
  const weekly = dialog.getByRole("checkbox", { name: /Every Monday/ });
  await expect(dialog).toBeVisible();
  await expectUsable(page);
  test.skip(info.project.name !== "desktop", "it is one person's choice: two runs would undo each other");
  const before = await weekly.isChecked();
  await weekly.click();
  await dialog.getByRole("button", { name: "Save" }).click();
  await expect(dialog).toBeHidden();
  await expect(page).toHaveURL(/dashboard\/reports$/);

  await test.step("the choice is kept", async () => {
    await page.reload();
    await page.getByRole("button", { name: /^Email/ }).click();
    await expect(weekly).toBeChecked({ checked: !before });
    await weekly.click();
    await dialog.getByRole("button", { name: "Save" }).click();
    await expect(dialog).toBeHidden();
  });
});

test("the chart answers to the keyboard", async ({ page }, info) => {
  test.skip(info.project.name !== "desktop", "a keyboard");
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/reports?period=7d");
  const chart = page.getByRole("slider");
  await chart.focus();
  await page.keyboard.press("Home");
  await expect(page.getByRole("region", { name: "Sales" }).getByRole("heading")).toContainText("Sales on");
});
