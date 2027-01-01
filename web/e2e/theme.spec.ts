import { expect, test, type Page } from "@playwright/test";

const wears = (page: Page) => page.evaluate(() => ["light", "dark"].filter((one) => document.documentElement.classList.contains(one)).join(" and "));
const choose = async (page: Page, theme: "Light" | "Dark" | "System") => {
  await page.getByRole("button", { name: "Theme" }).click();
  await page.getByRole("menuitem", { name: theme }).click();
};

test("a page wears the colours of the device, and the homepage is always in daylight", async ({ page }) => {
  await page.emulateMedia({ colorScheme: "dark" });
  await page.goto("/docs");
  expect(await wears(page)).toBe("dark");
  await page.emulateMedia({ colorScheme: "light" });
  await expect.poll(() => wears(page)).toBe("light");
  await page.emulateMedia({ colorScheme: "dark" });
  await expect.poll(() => wears(page)).toBe("dark");

  await page.getByRole("link", { name: "jwallet" }).first().click();
  await expect(page).toHaveURL("/");
  await expect.poll(() => wears(page)).toBe("light");
  await page.goBack();
  await expect(page).toHaveURL("/docs");
  await expect.poll(() => wears(page)).toBe("dark");
});

test("the colours somebody chose stay, also in their other tab", async ({ page, context }) => {
  await page.emulateMedia({ colorScheme: "light" });
  await page.goto("/docs");
  const other = await context.newPage();
  await other.emulateMedia({ colorScheme: "light" });
  await other.goto("/docs/quickstart");

  await choose(page, "Dark");
  await expect.poll(() => wears(page)).toBe("dark");
  await expect.poll(() => wears(other)).toBe("dark");
  await page.reload();
  expect(await wears(page)).toBe("dark");

  await choose(other, "System");
  await expect.poll(() => wears(other)).toBe("light");
  await expect.poll(() => wears(page)).toBe("light");
});

// Putting other colours on restyles every element, which a phone needs a tenth of a second and more for.
test("a page puts its colours on once, before the first paint", async ({ page }) => {
  await page.emulateMedia({ colorScheme: "dark" });
  await page.addInitScript(() => {
    const worn: string[] = [];
    Object.assign(window, { worn });
    new MutationObserver(() => {
      const now = document.documentElement?.className ?? "";
      if (now !== worn.at(-1)) worn.push(now);
    }).observe(document, { attributes: true, attributeFilter: ["class"], subtree: true });
  });
  const colours = async (path: string) => {
    await page.goto(path, { waitUntil: "networkidle" });
    return page.evaluate(() => (window as unknown as { worn: string[] }).worn.map((one) => /\b(light|dark)\b/.exec(one)?.[0]).filter(Boolean));
  };
  expect(await colours("/docs")).toEqual(["dark"]);
  // Here the page's own script answers the one that goes by the device.
  expect(await colours("/")).toEqual(["dark", "light"]);
});
