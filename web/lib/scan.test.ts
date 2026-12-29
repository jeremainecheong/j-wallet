import { describe, expect, it } from "vitest";
import { scannedPath } from "./scan";

const HERE = "https://jwallet.example";
const ID = "0b6f3a8c-1d2e-4f50-9a1b-2c3d4e5f6a7b";

describe("scannedPath", () => {
  it("opens the pages where something can be paid", () => {
    for (const path of ["/t/abcdefgh23", "/pay/zyxwvuts98", "/gift/abcdefgh23", "/g/abcdefgh23456789", `/checkout/${ID}`, `/requests/${ID}`]) {
      expect(scannedPath(HERE + path, HERE)).toBe(path);
    }
  });

  it("drops whatever else the link carries", () => {
    expect(scannedPath(` ${HERE}/pay/abcdefgh23/?amount=1#x `, HERE)).toBe("/pay/abcdefgh23");
  });

  it("refuses other sites, other pages and other text", () => {
    for (const text of [
      "https://jwallet.example.evil.test/pay/abcdefgh23",
      "https://user@jwallet.example/pay/abcdefgh23",
      "http://jwallet.example/pay/abcdefgh23",
      `${HERE}/wallet`,
      `${HERE}/till`,
      `${HERE}/pay/abcdefgh23/poster`,
      `${HERE}/pay/abcdefgh2l`,
      `${HERE}//evil.test/pay/abcdefgh23`,
      "javascript:alert(1)",
      "WIFI:S:cafe;;",
      "",
    ]) {
      expect(scannedPath(text, HERE), text).toBeNull();
    }
  });
});
