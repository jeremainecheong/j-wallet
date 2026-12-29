import { createHmac, timingSafeEqual } from "node:crypto";
import { SignatureVerificationError } from "./errors.ts";
import type { KnownEvent } from "./types.ts";

const DEFAULT_TOLERANCE = 300;

export interface VerifyOptions {
  /** How old, in seconds, a signature may be. Default 300. */
  tolerance?: number;
  /** The current time in Unix seconds, for tests. */
  now?: number;
}

/**
 * Checks that a webhook came from J-Wallet and returns its event.
 *
 * body must be the raw request body, exactly as it arrived: parsing and re-encoding the JSON breaks the signature.
 * header is the JWallet-Signature header. Pass several secrets while you move from one endpoint to another.
 */
export function constructEvent(
  body: string | Uint8Array,
  header: string | null | undefined,
  secret: string | readonly string[],
  { tolerance = DEFAULT_TOLERANCE, now = Math.floor(Date.now() / 1000) }: VerifyOptions = {},
): KnownEvent {
  const secrets = typeof secret === "string" ? [secret] : secret;
  if (secrets.length === 0 || secrets.some((s) => !s)) throw new SignatureVerificationError("No webhook secret given");
  const { timestamp, signatures } = parseHeader(header);
  if (Math.abs(now - Number(timestamp)) > tolerance) throw new SignatureVerificationError("The signature is too old");

  const matches = secrets.some((s) => {
    const expected = Buffer.from(sign(body, s, timestamp));
    return signatures.some((signature) => {
      const given = Buffer.from(signature);
      return given.length === expected.length && timingSafeEqual(given, expected);
    });
  });
  if (!matches) throw new SignatureVerificationError("The signature does not match the body");

  try {
    return JSON.parse(typeof body === "string" ? body : Buffer.from(body).toString("utf8")) as KnownEvent;
  } catch (cause) {
    throw new SignatureVerificationError("The body is not JSON", { cause });
  }
}

/** Signs a body as J-Wallet would, so you can test your webhook handler. */
export function generateTestHeader(body: string | Uint8Array, secret: string, timestamp = Math.floor(Date.now() / 1000)): string {
  return `t=${timestamp},v1=${sign(body, secret, String(timestamp))}`;
}

function sign(body: string | Uint8Array, secret: string, timestamp: string): string {
  return createHmac("sha256", secret).update(`${timestamp}.`).update(body).digest("hex");
}

function parseHeader(header: string | null | undefined): { timestamp: string; signatures: string[] } {
  const pairs = (header ?? "").split(",").map((part) => {
    const at = part.indexOf("=");
    return [part.slice(0, at).trim(), part.slice(at + 1).trim()] as const;
  });
  const timestamp = pairs.find(([key]) => key === "t")?.[1];
  const signatures = pairs.filter(([key]) => key === "v1").map(([, value]) => value);
  if (!timestamp || !/^\d+$/.test(timestamp) || signatures.length === 0) {
    throw new SignatureVerificationError("The JWallet-Signature header is missing or malformed");
  }
  return { timestamp, signatures };
}
