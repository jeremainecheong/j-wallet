// Does something for so long and no longer, and stops with the signal it is given. What is stopped rejects, so that a page can
// say so instead of waiting for a server that never answers.
export async function within<T>(ms: number, what: (until: AbortSignal) => Promise<T>, signal?: AbortSignal): Promise<T> {
  const until = new AbortController();
  const stop = () => until.abort();
  const timer = setTimeout(stop, ms);
  signal?.addEventListener("abort", stop);
  if (signal?.aborted) stop();
  try {
    return await what(until.signal);
  } finally {
    clearTimeout(timer);
    signal?.removeEventListener("abort", stop);
  }
}
