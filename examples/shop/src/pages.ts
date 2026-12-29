// The shop's pages: plain HTML, no J-Wallet in here.
import type { Sale, Status } from "./store.ts";

// Prices in cents. The pictures are drawn below, one rosette per print.
export const products = [
  { id: "guilloche-no-1", name: "Guilloche No. 1", note: "Copperplate engraving, 30 by 40 cm", price: 4200, petals: 9, turns: 24 },
  { id: "rose-window", name: "Rose Window", note: "Copperplate engraving, 30 by 40 cm", price: 5600, petals: 12, turns: 30 },
  { id: "tide-table", name: "Tide Table", note: "Letterpress, 50 by 70 cm", price: 8800, petals: 5, turns: 36 },
];

type Product = (typeof products)[number];

const money = (cents: number) => new Intl.NumberFormat("en-US", { style: "currency", currency: "USD" }).format(cents / 100);

const LABEL: Record<Status, string> = { waiting: "Waiting for payment", paid: "Paid", refunding: "Refund on its way", refunded: "Refunded" };

// Nested wavy rings, the way banknotes are engraved.
function rosette({ petals, turns, name }: Product): string {
  const rings = Array.from({ length: turns }, (_, ring) => {
    const radius = 14 + (ring * 78) / turns;
    const points = Array.from({ length: 181 }, (_, step) => {
      const angle = (step * Math.PI) / 90;
      const r = radius + 7 * Math.sin(petals * angle + ring * 0.42) * Math.sin((ring / turns) * Math.PI);
      return `${(100 + r * Math.cos(angle)).toFixed(1)} ${(100 + r * Math.sin(angle)).toFixed(1)}`;
    });
    return `<path d="M${points.join("L")}Z"/>`;
  });
  return `<svg viewBox="0 0 200 200" role="img" aria-label="${name}" fill="none" stroke="currentColor" stroke-width=".55">${rings.join("")}</svg>`;
}

function page(title: string, body: string, head = ""): string {
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title}</title>
${head}
<style>
  :root { color-scheme: light; --ink: #161616; --paper: #f4f4f2; --quiet: #6a6a68; --line: #d9d9d6; }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--paper); color: var(--ink); font: 16px/1.5 ui-sans-serif, system-ui, sans-serif; }
  header, main { max-width: 64rem; margin: auto; padding: 1.5rem; }
  header { display: flex; justify-content: space-between; align-items: baseline; }
  header a { color: inherit; text-decoration: none; }
  h1, h2, .brand { font-family: ui-serif, Georgia, serif; font-weight: 400; letter-spacing: -.02em; }
  .brand { font-size: 1.4rem; } h1 { font-size: clamp(2.4rem, 7vw, 4rem); line-height: 1; margin: 3rem 0 2.5rem; max-width: 14ch; }
  h2 { font-size: 1.4rem; margin: 1rem 0 0; }
  p { margin: .25rem 0 1rem; } .quiet { color: var(--quiet); }
  .grid { display: grid; gap: 2rem; grid-template-columns: repeat(auto-fit, minmax(16rem, 1fr)); }
  .print { background: #fff; padding: 12%; aspect-ratio: 3/4; display: grid; place-items: center; box-shadow: 0 1px 2px #0002, 0 18px 40px -28px #0008; }
  button { font: inherit; font-weight: 600; width: 100%; min-height: 3rem; border: 0; border-radius: 99rem; background: var(--ink); color: #fff; cursor: pointer; }
  button:hover { background: #333; } button:focus-visible, a:focus-visible { outline: 3px solid #8a8a88; outline-offset: 3px; }
  table { width: 100%; border-collapse: collapse; } th, td { text-align: left; padding: .8rem .5rem; border-bottom: 1px solid var(--line); }
  th { font-size: .8rem; color: var(--quiet); font-weight: 500; } td button { width: auto; min-height: 2.25rem; padding: 0 1rem; }
  .scroll { overflow-x: auto; }
</style>
</head>
<body>
<header><a class="brand" href="/">Plate &amp; Press</a><a class="quiet" href="/sales">Shop desk</a></header>
<main>${body}</main>
</body>
</html>`;
}

export function homePage(): string {
  const cards = products.map(
    (p) => `<article>
      <div class="print">${rosette(p)}</div>
      <h2>${p.name}</h2>
      <p class="quiet">${p.note}</p>
      <form method="post" action="/buy"><input type="hidden" name="product" value="${p.id}"><button>Buy for ${money(p.price)}</button></form>
    </article>`,
  );
  return page("Plate & Press", `<h1>Prints, pulled by hand.</h1><div class="grid">${cards.join("")}</div>`);
}

export function thanksPage(sale: Sale): string {
  const name = products.find((p) => p.id === sale.product)?.name ?? "your print";
  if (sale.status === "waiting") {
    // The buyer can get here before the webhook does. Look again in a moment.
    return page("Confirming your payment", `<h1>Confirming your payment</h1><p class="quiet">This takes a second or two.</p>`, `<meta http-equiv="refresh" content="1">`);
  }
  return page("Thank you", `<h1>Thank you.</h1><p>${name} is yours. We received ${money(sale.amount)} and will post it tomorrow.</p><p><a href="/">Keep looking</a></p>`);
}

export function salesPage(sales: Sale[]): string {
  const rows = sales.map(
    (s) => `<tr><td>${products.find((p) => p.id === s.product)?.name ?? s.product}</td><td>${money(s.amount)}</td><td>${LABEL[s.status]}</td>
      <td>${s.status === "paid" ? `<form method="post" action="/refund"><input type="hidden" name="sale" value="${s.id}"><button>Refund</button></form>` : ""}</td></tr>`,
  );
  const table = `<div class="scroll"><table><thead><tr><th>Print</th><th>Amount</th><th>Status</th><th></th></tr></thead><tbody>${rows.join("")}</tbody></table></div>`;
  return page("Shop desk", `<h1>Shop desk</h1>${sales.length ? table : `<p class="quiet">Nothing sold yet.</p>`}`);
}

export function errorPage(text: string): string {
  return page("Plate & Press", `<h1>Sorry.</h1><p>${text}</p><p><a href="/">Back to the shop</a></p>`);
}
