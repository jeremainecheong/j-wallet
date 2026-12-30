import { checkHistory, checkReceipt, type Checkpoint, type Entry, type History, ProofError, readCheckpoint, type SealedReceipt } from "./proof";
import { fetchGrowth, fetchRecord, lastSeen, saw } from "./record";

// What a comparison with this device's memory came to. For a record that was started again: why, in our words.
export type Compared = { history: History; reason: string | null; before: Checkpoint | null };

export async function compare(now: Checkpoint): Promise<Compared> {
  const before = lastSeen();
  const history = await checkHistory(now, before, fetchGrowth);
  let reason: string | null = null;
  if (history === "restarted") {
    // Starting again is allowed only when it is said in public.
    const ended = (await fetchRecord()).ended.find(({ origin }) => origin === before?.origin);
    if (!ended) throw new ProofError("history", "The record this device saw before is gone, and nobody said why.");
    reason = ended.reason;
  }
  saw(now);
  return { history, reason, before };
}

export type Checked = Compared & { entries: Entry[]; checkpoint: Checkpoint };

export async function checkPayment(receipt: SealedReceipt): Promise<Checked> {
  const { checkpoint, entries } = await checkReceipt(receipt);
  return { ...(await compare(checkpoint)), entries, checkpoint };
}

export async function checkRecord({ checkpoint, public_key }: { checkpoint: string; public_key: string }): Promise<Compared & { checkpoint: Checkpoint }> {
  const now = await readCheckpoint(checkpoint, public_key);
  return { ...(await compare(now)), checkpoint: now };
}
