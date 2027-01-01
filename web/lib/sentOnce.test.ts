import { expect, it } from "vitest";
import { sentOnce } from "./sentOnce";

const lost = sentOnce(() => Promise.reject(new TypeError("Failed to fetch")));

it("tells Next that a form was given up, so that it does not send it again", async () => {
  await expect(lost("/dashboard", { method: "POST", headers: { "next-action": "40ab" } })).rejects.toMatchObject({ name: "AbortError" });
});

it("leaves everything else as it was", async () => {
  await expect(lost("/dashboard", { headers: { rsc: "1" } })).rejects.toThrow(TypeError);
  await expect(lost("/graphql")).rejects.toThrow(TypeError);
  const answer = new Response("here");
  expect(await sentOnce(async () => answer)("/dashboard", { method: "POST", headers: { "next-action": "40ab" } })).toBe(answer);
});
