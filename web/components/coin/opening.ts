// Where the coin stands in its picture (public/art/coin.webp, made by scripts/coin.mjs), which is also where it starts to turn.
const at = 0.28;
const u = at * 2 - 1;
export const OPENING = { at, nod: 0.07, turn: (Math.PI / 2) * (0.3 * u + 0.7 * u ** 5) };
