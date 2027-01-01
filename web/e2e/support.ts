import AxeBuilder from "@axe-core/playwright";
import { expect, type Browser, type BrowserContext, type Page, type TestInfo } from "@playwright/test";
import { OPENED_FROM, PAGES } from "./pages";

export const newEmail = (who: string) => `${who}-${Date.now()}-${Math.random().toString(36).slice(2, 8)}@example.com`;

// Text fading in has less contrast than it will have in a moment.
export const settled = (page: Page) =>
  page.evaluate(() =>
    Promise.all(
      document
        .getAnimations()
        .filter((animation) => animation.effect?.getComputedTiming().iterations !== Infinity)
        .map((animation) => animation.finished.catch(() => {})),
    ).then(() => {}),
  );

// No accessibility failures (WCAG 2.2 AA and good practice), one main heading, and nothing off the side of the screen.
export async function expectUsable(page: Page) {
  // What takes a placeholder's place fades in, so that has to have happened first.
  await expect(page.locator("[aria-busy=true], [data-slot=skeleton]:visible")).toHaveCount(0);
  await expect(page.locator("h1:visible")).toHaveCount(1);
  const failures = async () => {
    await settled(page);
    const { violations } = await new AxeBuilder({ page })
      .withTags(["wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa", "best-practice"])
      .analyze();
    return violations.map((v) => `${v.id}: ${v.nodes.map((node) => node.target.join(" ")).join(", ")}`);
  };
  // Something may arrive during the check and still be fading in, so what is wrong has to be wrong a moment later too.
  const wrong = (await failures()).length > 0 ? await failures() : [];
  expect(wrong, page.url()).toEqual([]);
  const sideways = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
  expect(sideways, `${page.url()} scrolls sideways`).toBeLessThanOrEqual(1);
}

// Whatever can be pressed can be reached: nothing lies over a link, a button or a field, see-through or not.
export async function expectReachable(page: Page) {
  const covered = await page.evaluate(async () => {
    const own = (one: HTMLElement, top: Element | null) => !!top && (one.contains(top) || top.contains(one) || [...((one as HTMLInputElement).labels ?? [])].some((label) => label.contains(top)));
    // What lies over it, null when nothing does, and undefined while it is not all in the window.
    const over = (one: HTMLElement): string | null | undefined => {
      const { left, top, width, height } = one.getBoundingClientRect();
      const points = [[0.5, 0.5], [0.15, 0.5], [0.85, 0.5], [0.5, 0.15], [0.5, 0.85]].map(([x, y]) => [left + width * x, top + height * y]);
      // Something a pixel large is for screen readers.
      if (width < 4 || height < 4 || points.some(([x, y]) => x < 0 || y < 0 || x >= innerWidth || y >= innerHeight)) return undefined;
      const tops = points.map(([x, y]) => document.elementFromPoint(x, y)).filter((each) => !own(one, each));
      const name = (one.getAttribute("aria-label") ?? one.innerText ?? "").trim().slice(0, 40);
      return tops.length > 1 ? `${one.tagName} "${name}" under ${tops[0]?.tagName} "${tops[0]?.getAttribute("class")}"` : null;
    };
    const drawn = () => new Promise((done) => requestAnimationFrame(done));
    // What is for screen readers only, or shows itself only while it has the focus, is not for a pointer.
    let left = [...document.querySelectorAll<HTMLElement>("a[href], button, [role=button], [role=tab], input, select, textarea, summary")].filter(
      (one) => !one.matches(":disabled, .sr-only") && !one.closest("[inert]") && getComputedStyle(one).pointerEvents !== "none" && one.checkVisibility({ opacityProperty: true, visibilityProperty: true }),
    );
    const was = scrollY;
    for (let y = 0, more = true; more; y += innerHeight / 2) {
      scrollTo({ top: y, behavior: "instant" });
      await drawn();
      left = left.filter((one) => over(one) !== null);
      more = y + innerHeight < document.documentElement.scrollHeight;
    }
    // The rest may stand in a list that scrolls by itself, or under a bar that stays where it is.
    const wrong: string[] = [];
    for (const one of left) {
      one.scrollIntoView({ block: "center", inline: "center", behavior: "instant" });
      await drawn();
      wrong.push(over(one) ?? "");
    }
    scrollTo({ top: was, behavior: "instant" });
    return wrong.filter(Boolean);
  });
  expect(covered, `${page.url()} at ${page.viewportSize()?.width}`).toEqual([]);
}

// The sandbox offers the emailed code on the page.
export async function fillInCode(page: Page) {
  await page.getByRole("button", { name: "Fill in", exact: true }).click();
}

export async function signInAsBuyer(page: Page, email: string) {
  await page.locator("#sign-in-email").fill(email);
  await page.keyboard.press("Enter");
  await fillInCode(page);
}

export async function newShop(page: Page) {
  await page.goto("/sign-up");
  await page.locator("#team-email").fill(newEmail("shop"));
  await page.keyboard.press("Enter");
  await fillInCode(page);
  await page.waitForURL("**/welcome");
  await page.getByLabel("Your name").fill("Sam Reed");
  await page.getByLabel("Business name").fill("Reed Bakes");
  await page.getByRole("button", { name: "Open my business" }).click();
  await page.waitForURL("**/dashboard");
}

// The address of a new payment link.
export async function newLink(page: Page, title: string, amount: string): Promise<string> {
  await page.goto("/dashboard/links");
  await page.getByRole("button", { name: "New link" }).first().click();
  const dialog = page.getByRole("dialog");
  await dialog.getByLabel("What are you selling?").fill(title);
  await dialog.getByLabel("Amount (USD)").fill(amount);
  await dialog.getByRole("button", { name: "Create link" }).click();
  return (await dialog.getByRole("link", { name: "Preview" }).getAttribute("href"))!;
}

export const anotherPhone = async (browser: Browser, info: TestInfo) => (await browser.newContext(info.project.use)).newPage();

// Tests share one address, and the fraud checks stop strangers from an address
// where cards keep being refused. A test that has a card refused goes
// somewhere else first, as a different customer would be.
export const fromElsewhere = (context: BrowserContext) => {
  const part = () => 1 + Math.floor(Math.random() * 254);
  return context.setExtraHTTPHeaders({ "x-forwarded-for": `10.${part()}.${part()}.${part()}` });
};

export async function payByCard(buyer: Page, total: string) {
  // Coming from another checkout, that page stays behind this one, hidden.
  await buyer.getByText("Fill in a test card").filter({ visible: true }).click();
  await buyer.getByRole("menuitem").first().click();
  await buyer.getByRole("button", { name: `Pay ${total}` }).click();
}

// Through the demo's doors, as one of the people already living there.
export async function enterDemo(page: Page, role: "buyer" | "merchant" | "operator") {
  await page.goto("/demo");
  await page.getByRole("button", { name: { buyer: "Ines Calder", merchant: "Fern & Field", operator: "Nadia Brook" }[role] }).click();
  await page.waitForURL((url) => !url.pathname.startsWith("/demo"), { timeout: 30_000 });
}

// At one of the demo shop's tills, as whoever is on shift there. Everybody's PIN there is 1234.
export async function standAtTheTill(page: Page, till = "Front counter") {
  await page.goto("/till");
  await page.getByRole("button", { name: till, exact: true }).click();
  await page.getByRole("button", { name: /Working$/ }).first().click();
  await expect(page.getByText("everyone’s PIN is 1234")).toBeVisible();
  await page.keyboard.type("1234");
  await expect(page.getByRole("button", { name: /^Olive oil soap/ })).toBeVisible();
}

// Every page of a role, the ones with an id in their address included.
export async function* pagesOf(page: Page, role: keyof typeof PAGES): AsyncGenerator<string> {
  yield* PAGES[role];
  for (const { list, link, not } of OPENED_FROM.filter((opened) => opened.role === role)) {
    await page.goto(list);
    yield (await page.locator(`main a[href^="${link}"]:not([href*="/new"])${not ? `:not([href*="${not}"])` : ""}`).first().getAttribute("href"))!;
  }
}
