import { describe, expect, it } from "vitest";
import { GraphQLRequestError } from "@/lib/graphql";
import { noAnswer } from "./unsent";

const offline = new GraphQLRequestError("You are offline.", "OFFLINE");
const lost = new GraphQLRequestError("Could not reach jwallet.", "NETWORK");

describe("noAnswer", () => {
  it("is certain only when nothing was ever sent", () => {
    expect(noAnswer(offline, false)).toEqual({ unsure: false, message: expect.stringContaining("nothing was sent") });
  });
  it("does not claim either way once a request went out", () => {
    expect(noAnswer(lost, false)).toEqual({ unsure: true, message: expect.stringContaining("may have gone through") });
  });
  it("stays unsure when the retry is what could not be sent", () => {
    const { unsure, message } = noAnswer(offline, true);
    expect(unsure).toBe(true);
    expect(message).not.toContain("nothing was sent");
  });
});
