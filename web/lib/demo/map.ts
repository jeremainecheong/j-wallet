// What stands on the map at /engineering, and what is connected to what. Only parts that run in this demo belong here: when a new
// one goes live, add a row to PLACES with its spot in both layouts, its WIRES, and what its spans mean in trip.ts.

export type PlaceId =
  | "you" | "web" | "api" | "redis" | "core" | "database" | "temporal" | "orchestrator" | "bridge" | "stripe"
  | "kafka" | "webhooks" | "shop" | "mail" | "inbox" | "seal" | "recon" | "flink";

/** The part of a place a wire leaves from or arrives at. */
type Side = "left" | "right" | "top" | "bottom";
export type Spot = readonly [x: number, y: number];

export type Place = {
  id: PlaceId;
  name: string;
  /** What it is made with. */
  made: string;
  zone: ZoneId;
  wide: Spot;
  tall: Spot;
  does: string;
  why: string;
  /** Where a visitor can try it for themselves. */
  more?: { href: string; text: string };
  /** For a part that never says which payments it had: why it stays dark. */
  silent?: string;
};

export type ZoneId = "outside" | "door" | "money" | "work" | "news" | "checks" | "watch";
export const ZONES: Record<ZoneId, string> = {
  outside: "Outside jwallet",
  door: "The way in",
  money: "Where the money is",
  work: "Work that has to finish",
  news: "Telling others",
  checks: "Keeping it honest",
  watch: "Watching",
};

// The size each layout is drawn in.
export const SIZE = { wide: { width: 1240, height: 890 }, tall: { width: 360, height: 760 } } as const;
export type Layout = keyof typeof SIZE;

export const PLACES: readonly Place[] = [
  {
    id: "you", name: "You", made: "As Ines, a customer", zone: "outside", wide: [60, 404], tall: [60, 50],
    does: "Presses Pay, once or five times.",
    why: "Every press of one checkout carries the same key, so the second press gets the first one’s answer and nobody pays twice.",
  },
  {
    id: "web", name: "Website", made: "Next.js", zone: "door", wide: [220, 404], tall: [180, 50],
    does: "Draws every page, and speaks to the API for the browser.",
    why: "It keeps your session to itself. A script on the page never gets to see it.",
  },
  {
    id: "api", name: "API", made: "Ruby on Rails", zone: "door", wide: [390, 404], tall: [300, 50],
    does: "Knows who is asking, and what they may ask for.",
    why: "It has no say over money. It could be replaced tomorrow without touching a balance.",
  },
  {
    id: "redis", name: "Limits", made: "Redis", zone: "door", wide: [390, 604], tall: [300, 175],
    does: "Counts how often each address has asked.",
    why: "It answers in well under a millisecond and may forget everything. If it is gone, payments go on without it.",
  },
  {
    id: "core", name: "Core", made: "Ruby, over gRPC", zone: "money", wide: [640, 404], tall: [180, 175],
    does: "Decides everything about money. Nothing else may.",
    why: "One place with the rules means one place to get right. When many pay at once, it puts them through together.",
    more: { href: "/demo/engine", text: "Fire 500 payments at it" },
  },
  {
    id: "database", name: "Database", made: "CockroachDB", zone: "money", wide: [830, 404], tall: [180, 300],
    does: "Holds the books: every payment as lines that add up to zero.",
    why: "A payment, its entry in the books and the news about it are saved together or not at all.",
    more: { href: "/demo/move", text: "Move a shop to another one" },
  },
  {
    id: "temporal", name: "Workflows", made: "Temporal", zone: "work", wide: [500, 84], tall: [60, 175],
    does: "Remembers how far every card payment has come.",
    why: "If a server dies halfway, another picks the payment up at the same step.",
  },
  {
    id: "orchestrator", name: "Orchestrator", made: "Ruby", zone: "work", wide: [640, 236], tall: [60, 300],
    does: "Knows the steps of a card payment, and what to do when one fails.",
    why: "It never decides how a payment ended. It asks the bank and tells core.",
  },
  {
    id: "bridge", name: "Stripe bridge", made: "Ruby", zone: "work", wide: [830, 84], tall: [60, 425],
    does: "Makes every call to Stripe and hears every call back.",
    why: "Each charge has a key of its own, so asking again after a lost answer cannot charge a card twice.",
  },
  {
    id: "stripe", name: "Stripe", made: "Our stand-in for it", zone: "outside", wide: [1170, 84], tall: [60, 550],
    does: "Asks the bank for the money.",
    why: "Here it is a stand-in that speaks Stripe’s language, so no real card is charged. It answers faster than a bank would.",
  },
  {
    id: "kafka", name: "Events", made: "Apache Kafka", zone: "news", wide: [1000, 404], tall: [180, 425],
    does: "Carries the news from the database to whoever wants it.",
    why: "The database publishes it by itself once the payment is saved. Nobody has to remember to.",
  },
  {
    id: "webhooks", name: "Webhooks", made: "Ruby", zone: "news", wide: [1000, 604], tall: [180, 550],
    does: "Tells the shop’s own server, and signs what it says.",
    why: "A server that does not answer is tried again for three days.",
  },
  {
    id: "shop", name: "The shop", made: "Fern & Field’s server", zone: "outside", wide: [1170, 604], tall: [180, 675],
    does: "Hears that the money is theirs, and packs the order.",
    why: "It may hear the same news twice, and can tell by its number.",
  },
  {
    id: "mail", name: "Post room", made: "Ruby", zone: "news", wide: [1000, 776], tall: [300, 550],
    does: "Writes the receipt, and notifications for phones.",
    why: "One row for each message, so a receipt goes out once however often the news arrives.",
  },
  {
    id: "inbox", name: "Inbox", made: "Ines’s email", zone: "outside", wide: [1170, 776], tall: [300, 675],
    does: "Gets the receipt.",
    why: "Every email of this demo ends up in one inbox you can open.",
    more: { href: "/inbox", text: "Open it" },
  },
  {
    id: "seal", name: "Sealed record", made: "A Merkle tree", zone: "checks", wide: [640, 604], tall: [300, 300],
    does: "Seals every entry, in order, under one signature.",
    why: "Change one cent of the past and the signature no longer fits, on anybody’s device.",
    more: { href: "/books", text: "Try to change the past" },
  },
  {
    id: "recon", name: "Bookkeeper", made: "Python, no GIL", zone: "checks", wide: [830, 604], tall: [300, 425],
    does: "Adds all the books up again, and holds them against Stripe’s.",
    why: "It may only read. What checks the money must not be able to move it.",
  },
  {
    id: "flink", name: "Fraud watch", made: "Apache Flink", zone: "watch", wide: [1170, 404], tall: [60, 675],
    does: "Looks at card payments and transfers together, across all shops and customers.",
    why: "A careful thief makes every payment look harmless. What it sees goes back to core about a second later, and no payment ever waits for it.",
    more: { href: "/demo/thief", text: "Steal some money" },
    silent: "It reads every card payment but keeps no diary of single ones, so it stays dark here.",
  },
];

export const place = (id: PlaceId): Place => PLACES.find((one) => one.id === id)!;

type Wire = {
  between: readonly [PlaceId, PlaceId];
  /** Leaves the first by this side and reaches the second by that one, with the corner in between at via. */
  wide: readonly [Side, Side, via?: number];
  tall: readonly [Side, Side, via?: number];
};

export const WIRES: readonly Wire[] = [
  { between: ["you", "web"], wide: ["right", "left"], tall: ["right", "left"] },
  { between: ["web", "api"], wide: ["right", "left"], tall: ["right", "left"] },
  { between: ["api", "redis"], wide: ["bottom", "top"], tall: ["bottom", "top"] },
  { between: ["api", "core"], wide: ["right", "left"], tall: ["bottom", "top", 118] },
  { between: ["api", "temporal"], wide: ["top", "left"], tall: ["bottom", "top", 118] },
  { between: ["core", "database"], wide: ["right", "left"], tall: ["bottom", "top"] },
  { between: ["temporal", "orchestrator"], wide: ["bottom", "left"], tall: ["bottom", "top"] },
  { between: ["orchestrator", "core"], wide: ["bottom", "top"], tall: ["right", "left", 118] },
  { between: ["temporal", "bridge"], wide: ["right", "left"], tall: ["left", "left", 14] },
  { between: ["bridge", "stripe"], wide: ["right", "left"], tall: ["bottom", "top"] },
  { between: ["database", "kafka"], wide: ["right", "left"], tall: ["bottom", "top"] },
  { between: ["kafka", "webhooks"], wide: ["bottom", "top"], tall: ["bottom", "top"] },
  { between: ["kafka", "mail"], wide: ["bottom", "left", 524], tall: ["bottom", "top", 499] },
  { between: ["webhooks", "shop"], wide: ["right", "left"], tall: ["bottom", "top"] },
  { between: ["mail", "inbox"], wide: ["right", "left"], tall: ["bottom", "top"] },
  { between: ["kafka", "flink"], wide: ["right", "left"], tall: ["bottom", "right", 499] },
  { between: ["database", "seal"], wide: ["bottom", "top", 524], tall: ["right", "left"] },
  { between: ["database", "recon"], wide: ["bottom", "top"], tall: ["right", "left", 240] },
];

// From the middle of a place to where a wire begins. Its name stands below it, and the wire below that.
export const REACH = { wide: { x: 36, top: 36, bottom: 98 }, tall: { x: 27, top: 27, bottom: 50 } } as const;

const edge = ([x, y]: Spot, side: Side, layout: Layout): Spot => {
  const reach = REACH[layout];
  if (side === "left") return [x - reach.x, y];
  if (side === "right") return [x + reach.x, y];
  return side === "top" ? [x, y - reach.top] : [x, y + reach.bottom];
};
const upright = (side: Side) => side === "top" || side === "bottom";

/** The corners of a wire, from its first place to its second. */
export function corners({ between: [from, to], ...spec }: Wire, layout: Layout): Spot[] {
  const [leave, arrive, via] = spec[layout];
  const [a, b] = [edge(place(from)[layout], leave, layout), edge(place(to)[layout], arrive, layout)];
  if (a[0] === b[0] || a[1] === b[1]) {
    if (via === undefined) return [a, b];
  }
  if (upright(leave) !== upright(arrive)) {
    const aside = arrive === "left" ? -30 : 30;
    if (via === undefined) return [a, upright(leave) ? [a[0], b[1]] : [b[0], a[1]], b];
    return upright(leave) ? [a, [a[0], via], [b[0] + aside, via], [b[0] + aside, b[1]], b] : [a, b];
  }
  if (upright(leave)) {
    const y = via ?? (a[1] + b[1]) / 2;
    return [a, [a[0], y], [b[0], y], b];
  }
  const x = via ?? (a[0] + b[0]) / 2;
  return [a, [x, a[1]], [x, b[1]], b];
}

/** The same as an SVG path with rounded corners. */
export function drawn(points: readonly Spot[], radius = 12): string {
  let path = `M${points[0].join(" ")}`;
  for (let i = 1; i < points.length - 1; i++) {
    const [[px, py], [x, y], [nx, ny]] = [points[i - 1], points[i], points[i + 1]];
    const [before, after] = [Math.hypot(x - px, y - py), Math.hypot(nx - x, ny - y)];
    const r = Math.min(radius, before / 2, after / 2);
    if (r === 0) continue;
    path += `L${x - ((x - px) / before) * r} ${y - ((y - py) / before) * r}Q${x} ${y} ${x + ((nx - x) / after) * r} ${y + ((ny - y) / after) * r}`;
  }
  return `${path}L${points.at(-1)!.join(" ")}`;
}

/** The wire between two places and whether it is walked from its end to its start. */
export function wireBetween(from: PlaceId, to: PlaceId): { index: number; back: boolean } {
  const index = WIRES.findIndex(({ between: [a, b] }) => (a === from && b === to) || (a === to && b === from));
  if (index < 0) throw new Error(`nothing connects ${from} and ${to}`);
  return { index, back: WIRES[index].between[0] !== from };
}
