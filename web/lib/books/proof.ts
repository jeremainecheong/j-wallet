// Checks, on the reader's own device, that a payment is in jwallet's sealed books and that the books have only grown since
// the reader last looked. Nothing here asks jwallet whether it is true: it works the hashes out again from the receipt.
// The formats are described in docs/architecture/0023-the-books-are-sealed.md and held to test/ledger_log/vectors.json.

export type ReceiptPart = { text: string; salt: string } | { hash: string };
export type SealedEntry = { parts: ReceiptPart[]; index: number; path: string[] };
export type SealedReceipt = { format: string; entries: SealedEntry[]; checkpoint: string; public_key: string };

export type Checkpoint = { origin: string; size: number; root: string; note: string; key: string };

export type Journal = { id: string; kind: string; referenceType: string; reference: string; at: Date };
export type Posting = { id: string; account: string; ownerType: string; owner: string | null; purpose: string; amount: bigint; currency: string };
export type Entry = { journal: Journal; postings: Posting[]; hidden: number; index: number };

export const FORMAT = "jwallet-receipt-v1";

// Why a check failed. Each is a reason to stop trusting the page, not a mistake of the reader.
export type Failure = "unreadable" | "signature" | "missing" | "history";
export class ProofError extends Error {
  constructor(
    readonly failure: Failure,
    message: string,
  ) {
    super(message);
  }
}

type Bytes = Uint8Array<ArrayBuffer>;

export const fromBase64 = (text: string): Bytes => Uint8Array.from(atob(text), (letter) => letter.charCodeAt(0));
export const toBase64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
const join = (...pieces: Uint8Array[]): Bytes => {
  const all = new Uint8Array(pieces.reduce((length, piece) => length + piece.length, 0));
  let at = 0;
  for (const piece of pieces) {
    all.set(piece, at);
    at += piece.length;
  }
  return all;
};
const equal = (a: Uint8Array, b: Uint8Array) => a.length === b.length && a.every((byte, i) => byte === b[i]);
const sha256 = async (bytes: Bytes): Promise<Bytes> => new Uint8Array(await crypto.subtle.digest("SHA-256", bytes));

const LEAF = Uint8Array.of(0);
const NODE = Uint8Array.of(1);
export const hashLeaf = (content: Uint8Array) => sha256(join(LEAF, content));
export const hashPair = (left: Uint8Array, right: Uint8Array) => sha256(join(NODE, left, right));

const partHash = (part: ReceiptPart) =>
  "hash" in part ? Promise.resolve(fromBase64(part.hash)) : sha256(join(fromBase64(part.salt), new TextEncoder().encode(part.text)));

export async function entryLeaf(parts: ReceiptPart[]) {
  return hashLeaf(join(...(await Promise.all(parts.map(partHash)))));
}

// RFC 9162, section 2.1.3.2. Indexes stay below 2^53, so no bit operators, which would cut them to 32 bits.
export async function rootFromInclusion(leaf: Uint8Array, index: number, size: number, path: Uint8Array[]): Promise<Uint8Array | null> {
  if (!(Number.isSafeInteger(index) && index >= 0 && index < size)) return null;
  let [at, last, hash] = [index, size - 1, leaf];
  for (const beside of path) {
    if (last === 0) return null;
    if (at % 2 === 1 || at === last) {
      hash = await hashPair(beside, hash);
      while (at % 2 === 0 && at !== 0) [at, last] = [at / 2, half(last)];
    } else {
      hash = await hashPair(hash, beside);
    }
    [at, last] = [half(at), half(last)];
  }
  return last === 0 ? hash : null;
}

// RFC 9162, section 2.1.4.2: do the first entries of the later log make up exactly the earlier one?
export async function onlyGrew(earlier: { size: number; root: Uint8Array }, later: { size: number; root: Uint8Array }, path: Uint8Array[]): Promise<boolean> {
  if (earlier.size < 1 || earlier.size > later.size) return false;
  if (earlier.size === later.size) return path.length === 0 && equal(earlier.root, later.root);
  const steps = [...path];
  if (Number.isInteger(Math.log2(earlier.size))) steps.unshift(earlier.root);
  const start = steps.shift();
  if (!start) return false;
  let [at, last] = [earlier.size - 1, later.size - 1];
  while (at % 2 === 1) [at, last] = [half(at), half(last)];
  let [before, after] = [start, start];
  for (const beside of steps) {
    if (last === 0) return false;
    if (at % 2 === 1 || at === last) {
      [before, after] = [await hashPair(beside, before), await hashPair(beside, after)];
      while (at % 2 === 0 && at !== 0) [at, last] = [at / 2, half(last)];
    } else {
      after = await hashPair(after, beside);
    }
    [at, last] = [half(at), half(last)];
  }
  return last === 0 && equal(before, earlier.root) && equal(after, later.root);
}

const half = (number: number) => Math.floor(number / 2);

// Reads a checkpoint and checks its signature. The key says who signed; whether it is the right one is for the caller, who
// may remember it from last time.
export async function readCheckpoint(note: string, key: string): Promise<Checkpoint> {
  const [text, signature] = split(note);
  const [origin, size, root, ...rest] = text.split("\n");
  if (rest.length || !/^\d{1,15}$/.test(size ?? "") || Number(size) < 1) throw new ProofError("unreadable", "This is not a checkpoint.");
  if (!(await signed(`${text}\n`, signature, key))) throw new ProofError("signature", "The signature does not belong to this record.");
  return { origin, size: Number(size), root, note, key };
}

function split(note: string) {
  const [text, signatures, ...rest] = note.split("\n\n");
  const signature = signatures?.trim().split(" ").at(-1);
  if (rest.length || !signature) throw new ProofError("unreadable", "This is not a checkpoint.");
  return [text, signature] as const;
}

async function signed(message: string, signature: string, key: string) {
  try {
    const imported = await crypto.subtle.importKey("spki", fromBase64(key), { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
    // The first four bytes only name the key.
    const raw = rawSignature(fromBase64(signature).slice(4));
    return await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, imported, raw, new TextEncoder().encode(message));
  } catch {
    return false;
  }
}

// Two numbers with their lengths (DER), as everybody writes them, to two numbers of 32 bytes, as browsers want them.
function rawSignature(der: Uint8Array): Bytes {
  const number = (at: number) => {
    const length = der[at + 1];
    const bytes = der.slice(at + 2, at + 2 + length);
    const digits = bytes.slice(Math.max(0, length - 32));
    return { padded: join(new Uint8Array(32 - digits.length), digits), next: at + 2 + length };
  };
  const r = number(2);
  return join(r.padded, number(r.next).padded);
}

// What a receipt says, once every hash and the signature have been worked out and fit.
export async function checkReceipt(receipt: SealedReceipt): Promise<{ checkpoint: Checkpoint; entries: Entry[] }> {
  if (receipt?.format !== FORMAT || !receipt.entries?.length) throw new ProofError("unreadable", "This is not a receipt from jwallet.");
  const checkpoint = await readCheckpoint(receipt.checkpoint, receipt.public_key);
  const entries = await Promise.all(
    receipt.entries.map(async (sealed) => {
      const leaf = await entryLeaf(sealed.parts);
      const root = await rootFromInclusion(leaf, sealed.index, checkpoint.size, sealed.path.map(fromBase64));
      if (!root || !equal(root, fromBase64(checkpoint.root))) throw new ProofError("missing", "This payment is not in the record as shown.");
      return readEntry(sealed);
    }),
  );
  return { checkpoint, entries };
}

const optional = (text: string) => (text === "-" ? null : text);

export function readEntry({ parts, index }: Pick<SealedEntry, "parts" | "index">): Entry {
  let journal: Journal | null = null;
  const postings: Posting[] = [];
  for (const part of parts) {
    if ("hash" in part) continue;
    const [format, ...fields] = part.text.slice(0, -1).split("\n");
    if (format === "jwallet-journal-v1" && fields.length === 6) {
      const [id, kind, referenceType, reference, , micros] = fields;
      journal = { id, kind, referenceType, reference, at: new Date(Number(micros) / 1000) };
    } else if (format === "jwallet-posting-v1" && fields.length === 7) {
      const [id, account, ownerType, owner, purpose, amount, currency] = fields;
      postings.push({ id, account, ownerType, owner: optional(owner), purpose, amount: BigInt(amount), currency });
    } else throw new ProofError("unreadable", "This receipt is in a format this page does not know.");
  }
  if (!journal) throw new ProofError("unreadable", "This receipt does not say what it is about.");
  return { journal, postings, hidden: parts.filter((part) => "hash" in part).length, index };
}

export type History = "first" | "same" | "grown" | "restarted";

// Compares what is shown now with what this device remembers. proof fetches the hashes between the two.
export async function checkHistory(
  now: Checkpoint,
  remembered: Checkpoint | null,
  proof: (origin: string, earlier: number, later: number) => Promise<string[]>,
): Promise<History> {
  if (!remembered) return "first";
  if (remembered.origin !== now.origin) return "restarted";
  const broken = new ProofError("history", "The record is not the one this device saw before.");
  if (remembered.key !== now.key) throw broken;
  const [earlier, later] = remembered.size <= now.size ? [remembered, now] : [now, remembered];
  const path = earlier.size === later.size ? [] : await proof(now.origin, earlier.size, later.size);
  const at = ({ size, root }: Checkpoint) => ({ size, root: fromBase64(root) });
  if (!(await onlyGrew(at(earlier), at(later), path.map(fromBase64)))) throw broken;
  return earlier.size === later.size ? "same" : "grown";
}
