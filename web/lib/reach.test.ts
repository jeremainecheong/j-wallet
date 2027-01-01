import { UnrecognizedActionError } from "next/dist/client/components/unrecognized-action-error";
import { redirect } from "next/navigation";
import { expect, it } from "vitest";
import { reach, sendForm } from "./reach";

const fails = (error: unknown) => reach(() => Promise.reject(error));

it("gives back what the server answered", async () => {
  expect(await reach(async () => ({ ok: false, error: "Enter your name." }))).toEqual({ ok: false, error: "Enter your name." });
});

it("answers like an action that failed when nobody did", async () => {
  expect(await fails(new TypeError("Failed to fetch"))).toEqual({ ok: false, error: "We could not reach jwallet. Check your connection.", retry: true });
  expect(await fails(Object.assign(new Error("hidden"), { digest: "12345" }))).toEqual({ ok: false, error: "Something went wrong.", retry: true });
});

it("says so when the page is older than the server", async () => {
  const answer = await fails(new UnrecognizedActionError("not found"));
  expect(answer).toMatchObject({ ok: false, error: expect.stringContaining("Load the page again") });
  // Nothing was done, so nothing is unsure.
  expect(answer).not.toHaveProperty("retry");
});

it("lets an answer through that leads to another page", async () => {
  await expect(reach(async () => redirect("/dashboard"))).rejects.toThrow("NEXT_REDIRECT");
});

it("calls a form safe to send again only when it carries a key", async () => {
  const lost = () => Promise.reject(new TypeError("Failed to fetch"));
  const form = new FormData();
  expect(await sendForm(lost, null, form)).toEqual({ ok: false, error: "We could not reach jwallet. Check your connection.", unsure: true });
  form.set("idempotencyKey", "one");
  expect(await sendForm(lost, null, form)).toMatchObject({ ok: false, retry: true });
  // What was refused stays refused.
  expect(await sendForm(async () => ({ ok: false, error: "Enter a name.", retry: false }), null, new FormData())).toEqual({ ok: false, error: "Enter a name.", retry: false });
});
