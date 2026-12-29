import { readFileSync } from "node:fs";
import { expect, test } from "vitest";
import { pack, ZIP } from "../scripts/woocommerce-zip.mjs";

test("the WooCommerce plugin people download is the one in this repository", () => {
  expect(readFileSync(ZIP).equals(pack()), "run: node scripts/woocommerce-zip.mjs").toBe(true);
});
