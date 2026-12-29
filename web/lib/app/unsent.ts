import { GraphQLRequestError } from "@/lib/graphql";

// What to tell someone whose payment or transfer got no answer. unsure says an earlier try of the same thing may have
// gone through; it stays true until jwallet gives a definite answer. We only say "not sent" when that is certain.
export function noAnswer(error: unknown, unsure: boolean): { unsure: boolean; message: string } {
  const offline = error instanceof GraphQLRequestError && error.code === "OFFLINE";
  if (offline && !unsure) return { unsure: false, message: "You are offline, so nothing was sent. Try again once you are back online." };
  const what = offline ? "You are offline." : error instanceof Error ? error.message : "Something went wrong.";
  return { unsure: true, message: `${what} It may have gone through already. Sending the same again is safe: it cannot happen twice.` };
}
