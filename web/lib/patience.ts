// Asks jwallet's API again when it certainly has not done anything yet, so a busy moment or one server of several
// going away costs a visitor a short wait and not an error.
import "server-only";

const TRIES = 4;
// Pages give up at 10 seconds. Past this, saying "busy" beats another wait.
const KEEP_TRYING_MS = 6_000;

type Options = {
  // Sending it twice is harmless: it only reads, or it carries an idempotency key.
  repeatable: boolean;
  sleep?: (ms: number) => Promise<unknown>;
};

export async function fetchPatiently(url: string | URL, init: RequestInit, { repeatable, sleep = wait }: Options): Promise<Response> {
  const started = performance.now();
  for (let attempt = 1; ; attempt += 1) {
    const last = attempt === TRIES || performance.now() - started > KEEP_TRYING_MS;
    let pause: number;
    try {
      const response = await fetch(url, init);
      const seconds = turnedAway(response);
      if (seconds === null || last) return response;
      await response.body?.cancel();
      pause = seconds * 1000;
    } catch (error) {
      if (last || !(neverSent(error) || (repeatable && !timedOut(error)))) throw error;
      pause = 200 * attempt;
    }
    // Spread out, or everyone turned away together comes back together.
    await sleep(pause * (0.5 + Math.random() / 2));
  }
}

const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

// edge_api sends Retry-After with a 503 only when it refused a request before doing anything (app/lib/overload.rb).
function turnedAway(response: Response): number | null {
  if (response.status !== 503) return null;
  const seconds = Number(response.headers.get("retry-after") ?? Number.NaN);
  return Number.isFinite(seconds) ? Math.min(Math.max(seconds, 0), 4) : null;
}

const timedOut = (error: unknown) => error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError");

// Nobody was listening, so nobody can have acted on it.
function neverSent(error: unknown): boolean {
  const code = (error as { cause?: { code?: string } } | null)?.cause?.code;
  return code === "ECONNREFUSED" || code === "UND_ERR_CONNECT_TIMEOUT" || code === "EHOSTUNREACH";
}
