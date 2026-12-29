import { describe, expect, it } from "vitest";
import { toBytes, toText } from "./passkeys";

describe("passkey bytes", () => {
  it("go to base64url and back", () => {
    const bytes = Uint8Array.from([0, 251, 255, 254, 62, 63, 128]);
    const text = toText(bytes.buffer);
    expect(text).toBe("APv__j4_gA");
    expect([...toBytes(text)]).toEqual([...bytes]);
  });
});
