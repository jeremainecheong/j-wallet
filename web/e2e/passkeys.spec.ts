import AxeBuilder from "@axe-core/playwright";
import { expect, test, type Page } from "@playwright/test";
import { expectUsable, newEmail, settled, signInAsBuyer } from "./support";

// A phone with a fingerprint reader that always says yes, or no after verified(false).
async function fingerprint(page: Page) {
  const device = await page.context().newCDPSession(page);
  await device.send("WebAuthn.enable");
  const { authenticatorId } = await device.send("WebAuthn.addVirtualAuthenticator", {
    options: { protocol: "ctap2", transport: "internal", hasResidentKey: true, hasUserVerification: true, isUserVerified: true, automaticPresenceSimulation: true },
  });
  return { verified: (isUserVerified: boolean) => device.send("WebAuthn.setUserVerified", { authenticatorId, isUserVerified }) };
}

// Five minutes without use, as the page meets them: the buyer's requests are refused until a passkey was accepted.
async function lockItself(page: Page) {
  let locked = true;
  await page.route("**/graphql", async (route) => {
    const body = route.request().postData() ?? "";
    if (locked && !body.includes("asskeySignIn") && !body.includes("signInWithPasskey")) {
      return route.fulfill({ json: { errors: [{ message: "Unlock your wallet to continue", extensions: { code: "LOCKED" } }] } });
    }
    const response = await route.fetch();
    if (body.includes("signInWithPasskey") && (await response.json()).data?.signInWithPasskey?.viewer) locked = false;
    return route.fulfill({ response });
  });
}

test("a buyer opens the wallet with a fingerprint: turns it on, unlocks, and signs in again", async ({ page }) => {
  const device = await fingerprint(page);
  await page.goto("/wallet");
  await signInAsBuyer(page, newEmail("passkey"));
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.goto("/wallet?view=account");
  await page.getByRole("button", { name: "Turn on" }).click();
  await expect(page.getByText("On for this device")).toBeVisible();
  await expect(page.getByTestId("passkey")).toHaveCount(1);
  await expectUsable(page);

  // Locked, and the wrong finger: nothing of the wallet shows.
  await lockItself(page);
  await device.verified(false);
  await page.goto("/wallet");
  await expect(page.getByTestId("lock-screen")).toBeVisible();
  await expect(page.getByTestId("wallet-balance")).toHaveCount(0);
  const unlock = page.getByRole("button", { name: "Unlock" });
  await expect(unlock).toBeEnabled();
  await settled(page);
  const { violations } = await new AxeBuilder({ page }).include("[data-testid=lock-screen]").analyze();
  expect(violations.map((v) => v.id)).toEqual([]);
  await device.verified(true);
  await unlock.click();
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await expect(page.getByTestId("lock-screen")).toHaveCount(0);

  // Signed out, the passkey signs in again without an email address.
  await page.goto("/wallet?view=account");
  await page.getByRole("button", { name: "Sign out", exact: true }).click();
  await page.getByRole("button", { name: "Use a passkey" }).click();
  await expect(page.getByTestId("wallet-balance")).toBeVisible();

  // Removing the last one turns the lock off.
  await page.goto("/wallet?view=account");
  await page.getByTestId("passkey").getByRole("button").click();
  await page.getByRole("dialog").getByRole("button", { name: "Remove" }).click();
  await expect(page.getByTestId("passkey")).toHaveCount(0);
  await expect(page.getByText("Open with your face or finger")).toBeVisible();
});

test("a locked wallet can be left for an emailed code", async ({ page }) => {
  const device = await fingerprint(page);
  const email = newEmail("locked");
  await page.goto("/wallet");
  await signInAsBuyer(page, email);
  await expect(page.getByTestId("wallet-balance")).toBeVisible();
  await page.goto("/wallet?view=account");
  await page.getByRole("button", { name: "Turn on" }).click();
  await expect(page.getByText("On for this device")).toBeVisible();

  await lockItself(page);
  await device.verified(false);
  await page.goto("/wallet");
  await page.getByRole("button", { name: "Use an emailed code instead" }).click();
  await page.unrouteAll({ behavior: "ignoreErrors" });
  await page.reload();
  await expect(page.locator("#sign-in-email")).toHaveValue(email);
});
