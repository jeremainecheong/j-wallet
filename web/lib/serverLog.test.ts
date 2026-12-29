import { describe, expect, it } from "vitest";
import { errorLine, redact } from "./serverLog";

describe("server log lines", () => {
  it("masks emails, keys and long numbers", () => {
    const masked = redact("ada@example.com sk_test_abc123 pi_1_secret_9x 4242 4242 4242 4242 phone 91234567");
    expect(masked).toBe("[email] [secret] [secret] [number] phone [number]");
  });

  it("is one JSON line naming the service and route", () => {
    const line = JSON.parse(errorLine("request_failed", new TypeError("no ada@example.com"), { route: "/checkout" }));
    expect(line).toMatchObject({
      level: "error",
      service: "web",
      event: "request_failed",
      error: "TypeError",
      message: "no [email]",
      route: "/checkout",
    });
  });
});
