// Packs integrations/woocommerce/jwallet-for-woocommerce into the zip the dashboard offers.
//
//   node scripts/woocommerce-zip.mjs    after every change to the plugin; a test fails until you have
//
// The files are stored as they are, with one fixed date, so the same plugin always makes the same zip.
import { readdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { crc32 } from "node:zlib";

const NAME = "jwallet-for-woocommerce";
const SOURCE = fileURLToPath(new URL(`../../integrations/woocommerce/${NAME}`, import.meta.url));
export const ZIP = fileURLToPath(new URL(`../public/downloads/${NAME}.zip`, import.meta.url));
const DATE = ((2026 - 1980) << 9) | (12 << 5) | 29;

export function pack() {
  const files = readdirSync(SOURCE, { recursive: true, withFileTypes: true })
    .filter((entry) => entry.isFile())
    .map((entry) => join(entry.parentPath, entry.name))
    .sort();
  const parts = [];
  const index = [];
  let at = 0;
  for (const path of files) {
    const name = Buffer.from(NAME + path.slice(SOURCE.length).replaceAll("\\", "/"));
    const body = readFileSync(path);
    const about = Buffer.alloc(26);
    about.writeUInt16LE(20, 0); // version needed
    about.writeUInt16LE(0x0800, 2); // names are UTF-8
    about.writeUInt16LE(0, 4); // stored
    about.writeUInt16LE(0, 6);
    about.writeUInt16LE(DATE, 8);
    about.writeUInt32LE(crc32(body), 10);
    about.writeUInt32LE(body.length, 14);
    about.writeUInt32LE(body.length, 18);
    about.writeUInt16LE(name.length, 22);
    parts.push(Buffer.from("PK\x03\x04", "latin1"), about, name, body);
    const rest = Buffer.alloc(14);
    rest.writeUInt32LE(((0o100644 << 16) >>> 0), 6);
    rest.writeUInt32LE(at, 10);
    index.push(Buffer.from("PK\x01\x02\x14\x03", "latin1"), about, rest, name);
    at += 4 + about.length + name.length + body.length;
  }
  const directory = Buffer.concat(index);
  const end = Buffer.alloc(18);
  end.writeUInt16LE(files.length, 4);
  end.writeUInt16LE(files.length, 6);
  end.writeUInt32LE(directory.length, 8);
  end.writeUInt32LE(at, 12);
  return Buffer.concat([...parts, directory, Buffer.from("PK\x05\x06", "latin1"), end]);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) writeFileSync(ZIP, pack());
