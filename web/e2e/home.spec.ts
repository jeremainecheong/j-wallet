import { expect, test } from "@playwright/test";
import { expectUsable } from "./support";

test("the film waits to be asked for, then plays with sound", async ({ page }) => {
  const asked: string[] = [];
  page.on("request", (request) => new URL(request.url()).pathname.endsWith(".mp4") && asked.push(request.url()));
  await page.goto("/");
  await expect(page.getByRole("heading", { level: 1, name: "Big chain loyalty, for every shop." })).toBeVisible();
  await expectUsable(page);
  const still = page.getByRole("link", { name: /Watch the film/ });
  expect(asked).toEqual([]);

  await still.click();
  const film = page.getByLabel("The jwallet film, 42 seconds");
  await expect.poll(() => film.evaluate((video: HTMLVideoElement) => video.currentTime)).toBeGreaterThan(0.5);
  expect(await film.evaluate((video: HTMLVideoElement) => video.muted)).toBe(false);
  await expect(still).toBeHidden();

  // Over, it goes back to the still, ready to be watched again.
  await film.evaluate((video: HTMLVideoElement) => void (video.currentTime = video.duration - 0.3));
  await expect(still).toBeVisible();
  await still.click();
  await expect(still).toBeHidden();
});

test.describe("with motion", () => {
  test.use({ contextOptions: { reducedMotion: "no-preference" } });

  test("the opening plays once, and again when asked", async ({ page, isMobile }) => {
    await page.goto("/");
    const scene = page.locator("main video").first();
    await expect.poll(() => scene.evaluate((video: HTMLVideoElement) => video.ended)).toBe(true);
    await expect(page.getByRole("img", { name: /^A sage green leather wallet/ })).toBeVisible();
    if (isMobile) return;
    await page.getByRole("button", { name: "Replay the payment" }).click();
    await expect.poll(() => scene.evaluate((video: HTMLVideoElement) => video.ended)).toBe(false);
  });
});
