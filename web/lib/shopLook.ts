import { hash } from "@/lib/engrave";

// A shop's card: the colour of the card, of what is printed on it, and of the small tile its mark sits on.
export type Mark = "leaf" | "pole" | "books" | "pine" | "vase";
export type ShopLook = { card: string; ink: string; tile: string; tileInk: string; mark?: Mark };

// Shops cannot choose a colour yet, so the demo's shops have theirs here and every other shop gets one of the STOCKS, always
// the same one, picked from its name.
const OWN: Record<string, ShopLook> = {
  "Fern & Field": { card: "#f7e8ae", ink: "#1f2e4a", tile: "#1f2e4a", tileInk: "#f7e8ae", mark: "leaf" },
  "Ash & Comb Barbers": { card: "#f6f0e8", ink: "#1d1f24", tile: "#f6f0e8", tileInk: "#1d1f24", mark: "pole" },
  "Northside Books": { card: "#cfd9df", ink: "#1b2a3a", tile: "#cfd9df", tileInk: "#1b2a3a", mark: "books" },
  "Pearl & Pine Tea": { card: "#c8d6b9", ink: "#1d3024", tile: "#1d3024", tileInk: "#e6efdb", mark: "pine" },
  "Plum Harbor Ceramics": { card: "#4a2a52", ink: "#f6e9f4", tile: "#e9cfe6", tileInk: "#4a2a52", mark: "vase" },
  "Marrow Street Bakery": { card: "#e9b86a", ink: "#3a2208", tile: "#3a2208", tileInk: "#f7deb0" },
  "Tallow & Wick Candles": { card: "#efe2c6", ink: "#3b2a14", tile: "#b5521f", tileInk: "#fff4e2" },
  "Kestrel Cycles": { card: "#25344a", ink: "#eef3f8", tile: "#f0a65a", tileInk: "#25344a" },
  "Juniper & Rust Plants": { card: "#a8492b", ink: "#fff3ea", tile: "#fff3ea", tileInk: "#8c3a20" },
  "Lantern Lane Toys": { card: "#f2c744", ink: "#33230a", tile: "#c2372f", tileInk: "#fff6e0" },
  "Saltgrass Outfitters": { card: "#5f7161", ink: "#ffffff", tile: "#eef0e4", tileInk: "#3c4b3e" },
  "Velvet Anchor Records": { card: "#241f33", ink: "#f0ecfa", tile: "#d94f70", tileInk: "#241019" },
  "Oddment Vintage": { card: "#c9b8a4", ink: "#2f2015", tile: "#2f2015", tileInk: "#f0e4d4" },
  "Moonpetal Skincare": { card: "#f4d9d6", ink: "#4a1d24", tile: "#4a1d24", tileInk: "#f9e6e3" },
};

const STOCKS: readonly ShopLook[] = [
  { card: "#21414f", ink: "#eef5f7", tile: "#eef5f7", tileInk: "#21414f" },
  { card: "#f3ece2", ink: "#2a1a12", tile: "#8c4a2f", tileInk: "#fff6ec" },
  { card: "#d7ddcf", ink: "#26301f", tile: "#26301f", tileInk: "#eef3e7" },
  { card: "#6d3b2a", ink: "#fff1e8", tile: "#f5d9c6", tileInk: "#6d3b2a" },
  { card: "#e8c3b4", ink: "#3c1c14", tile: "#3c1c14", tileInk: "#fbe8e0" },
  { card: "#35405c", ink: "#f0f3fa", tile: "#c9d3ec", tileInk: "#28324c" },
  { card: "#dfe4ea", ink: "#1f2a36", tile: "#1f2a36", tileInk: "#eef2f6" },
  { card: "#4d5a2c", ink: "#f8f9e9", tile: "#eceecb", tileInk: "#3d4822" },
];

export function shopLook(name: string | null | undefined): ShopLook {
  const key = name?.trim() || "?";
  return OWN[key] ?? STOCKS[hash(key) % STOCKS.length];
}

/** What stands out on a shop's card: a gift card's ribbon, the lining of its envelope. */
export const shopTrim = ({ card, ink, tile }: ShopLook) => (tile === card ? ink : tile);
