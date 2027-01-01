/* From a click inside the site until the next page is there. */

// How long the page before stays while the next one is on its way, before grey boxes stand in for it. Most pages are there much
// sooner, and a flash of boxes in between only makes them look slow. React also keeps boxes for 0.3 seconds once they show, so a
// page that took 0.1 seconds was there after 0.4.
export const MOMENT = 500;

type Tell = (to: string) => void;
const waiting = new Set<Tell>();
let over: Promise<void> | null = null;

/** Somebody has just pressed a link, gone back, or been sent on (instrumentation-client.ts). Next calls this inside the click's
    own transition, so an optimistic state set here lasts until the next page is there. */
export function setOut(to: string) {
  over = new Promise((done) => setTimeout(done, MOMENT));
  for (const tell of waiting) tell(new URL(to, location.href).pathname);
}

/** Calls back with the address each time somebody sets out for one. */
export function onSetOut(tell: Tell) {
  waiting.add(tell);
  return () => void waiting.delete(tell);
}

/** Done once the last click has waited long enough. Nobody waits on the server, nor for the first page. */
export const aMoment = () => over;
