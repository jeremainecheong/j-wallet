// What a jwallet QR code may say: a link to one of these pages on this site, and nothing else. The page shows the shop
// or person and the amount, and is where the buyer decides; reading a code never pays.
//
// Codes use the letters payment links do (no 0, 1, i, l, o). Agreed with the till, whose codes are /t/<code>.
const CODE = "[2-9a-hjkmnp-z]{10}";
// A gift card, which opens like money and so has a longer one.
const GIFT = "[2-9a-hjkmnp-z]{16}";
const ID = "[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}";
// A shop's own address: letters, numbers and single dashes.
const SLUG = "[a-z0-9](?:-?[a-z0-9]){2,39}";
const PAGES = [`/t/${CODE}`, `/pay/${CODE}`, `/join/${CODE}`, `/gift/${CODE}`, `/g/${GIFT}`, `/s/${SLUG}`, `/o/${CODE}`, `/checkout/${ID}`, `/requests/${ID}`].map((page) => new RegExp(`^${page}$`));

// The page to open for a code's text, or null when it is not ours. Anything after ? or # is dropped.
export function scannedPath(text: string, origin: string): string | null {
  let url: URL;
  try {
    url = new URL(text.trim());
  } catch {
    return null;
  }
  if (url.origin !== origin || url.username || url.password) return null;
  const path = url.pathname.replace(/\/$/, "").toLowerCase();
  return PAGES.some((page) => page.test(path)) ? path : null;
}
