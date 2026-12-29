import { expect, test, type Page } from "@playwright/test";
import { enterDemo, expectUsable, pagesOf } from "./support";

// Text past the edge of the screen, or past the edge of a box that cuts it off.
// Lists that scroll sideways and names that end in an ellipsis on purpose do not count.
async function expectNothingCutOff(page: Page) {
  const cut = await page.evaluate(() => {
    const found: string[] = [];
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    for (let node = walker.nextNode(); node; node = walker.nextNode()) {
      const text = node.textContent?.trim();
      const parent = node.parentElement;
      if (!text || !parent?.checkVisibility({ visibilityProperty: true, opacityProperty: true }) || parent.closest(".sr-only, .big-text\\:sr-only, .max-sm\\:sr-only, .roll, [aria-hidden=true]:not(.tabular)")) continue;
      const range = document.createRange();
      range.selectNodeContents(node);
      const { right, width } = range.getBoundingClientRect();
      let edge = innerWidth;
      let onPurpose = width < 2;
      for (let box: Element | null = parent; box && !onPurpose; box = box.parentElement) {
        const style = getComputedStyle(box);
        if (style.overflowX === "auto" || style.overflowX === "scroll" || style.textOverflow === "ellipsis") onPurpose = true;
        else if (style.overflowX !== "visible") edge = Math.min(edge, box.getBoundingClientRect().right);
      }
      if (!onPurpose && right > edge + 1) found.push(text.slice(0, 40));
    }
    return found;
  });
  expect.soft(cut, `cut off on ${page.url()}`).toEqual([]);
}

for (const role of ["buyer", "merchant", "operator"] as const) {
  test(`every ${role} page still fits with text at double size`, async ({ page }) => {
    test.slow(); // as in pages.spec.ts
    await enterDemo(page, role);
    for await (const path of pagesOf(page, role)) {
      await page.goto(path);
      expect(await page.evaluate(() => getComputedStyle(document.documentElement).fontSize)).toBe("32px");
      await expectUsable(page);
      await expectNothingCutOff(page);
    }
  });
}

test("opening hours fit too, with days off and a break for lunch", async ({ page }) => {
  await enterDemo(page, "merchant");
  await page.goto("/dashboard/store");
  await page.getByRole("switch", { name: "Open on Monday" }).click();
  await page.getByRole("button", { name: "Another stretch on Tuesday" }).click();
  await expectUsable(page);
  await expectNothingCutOff(page);
  // A time field cuts off its own AM or PM without any text on the page to measure.
  const narrow = await page.locator("input[type=time], input[type=date]").evaluateAll((fields) => fields.filter((field) => field.clientWidth < 250).length);
  expect(narrow).toBe(0);
});
