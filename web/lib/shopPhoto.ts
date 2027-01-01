// The demo's shops and the photograph of their kind. Nobody tells us what any other shop sells, so it has none.
const KIND: Record<string, string> = {
  "Fern & Field": "homegoods",
  "Ash & Comb Barbers": "barber",
  "Northside Books": "books",
  "Pearl & Pine Tea": "tea",
  "Plum Harbor Ceramics": "ceramics",
  "Marrow Street Bakery": "bakery",
  "Tallow & Wick Candles": "candles",
  "Kestrel Cycles": "cycles",
  "Juniper & Rust Plants": "florist",
  "Velvet Anchor Records": "records",
};

export const shopPhoto = (name: string) => (KIND[name.trim()] ? `/art/photos/shop-${KIND[name.trim()]}.webp` : null);
