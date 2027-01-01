// When a form gets no answer, Next sends it again by itself as soon as there is a connection (useOffline in next.config.ts), because
// it takes for granted that the first one never arrived. Perhaps only the answer was lost. And a refund must not go out minutes after
// somebody has given up on it. So a form goes out when somebody presses, and only then: the failure goes to the form (lib/reach),
// which keeps what was typed and says so. A page does wait for the connection, and goes on by itself.
export function sentOnce(ask: typeof fetch): typeof fetch {
  return (input, init) => {
    const answer = ask(input, init);
    if (!new Headers(init?.headers).has("next-action")) return answer;
    return answer.catch(() => {
      // Next lets go of a request that was given up on purpose.
      throw new DOMException("No answer came.", "AbortError");
    });
  };
}
