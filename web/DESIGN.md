# J-Wallet design notes

Direction for the web app, revised in the "vault and gold" revamp (2026-12-07). Read this before changing a screen.

1. **Who and where.** Buyers check a balance and pay in one tap on a phone (390 px is the primary viewport). Merchants and ops
   work at a desk (1440 px) scanning tables.
2. **Protagonist.** Wallet: the balance and four actions under it. Checkout: the amount and the Pay button, which stays in reach
   on a phone. Dashboard: the orders table. Ops: the exception queue.
3. **Baseline and deviation.** Consumer pay apps (a pocket wallet with a tab bar, cards beside the balance, one-tap checkout).
   The first pass was too quiet, so the brand now carries the hero moments.
4. **Direction.** "Vault and gold": a private-bank feel on a consumer wallet. Warm paper canvas (`--background`), white
   surfaces separated by space, and the always-dark deep green `bg-vault` (gold glow) for hero bands, the home page and the
   console sidebar. The balance card and checkout header use `bg-brand`: the engraved guilloche art (`public/art/guilloche.webp`)
   under deep green, with a gold hairline (`ring-foil`). Gold (`--gold`) is the one accent: the first quick action, the active
   tab and nav mark, hero calls to action (`Button variant="gold"`), KPI icons. Buyer side follows Link's shape: pill buttons,
   one big amount, one pay button. Console screens keep faint lines because they are dense tables; the lead KPI tile is vault.
5. **Type, colour, key visual.** Instrument Serif (`font-display`) for hero headlines and page titles, with italic gold foil
   (`text-foil`) on the second clause of a hero line only; Geist for everything else, Geist Mono only for ids. Amounts use Geist
   tabular figures: 50 px balance, 48 px amount due, 14-16 px body, nothing under 12 px. Section labels are 12 px uppercase with
   wide tracking. Colours: `bg-vault` and `bg-brand` for hero surfaces, `--primary` for actions, `--gold` for the accent,
   `--success` / `--warning` / `--destructive` for money states only, no purple anywhere. Generated art lives in `public/art/`
   (hero card, wallet, guilloche); it is decoration, `alt=""`. Logo: `LogoMark`, a heavy white j whose square dot is flat gold, as in the wordmark, on flat
   deep green, no gradients (also `app/icon.svg`). Icons: our own set in `components/icons.tsx`, built with the icon-designer workflow: 24 grid with 2 px padding, keylines (circle r9, square 18, landscape 18 x 14, portrait 14 x 18), one 2 px stroke with round caps and joins, outline only, corner radius 2, straight strokes on whole pixels. Render them at 16, 20 or 24 px only, with no per-use stroke changes. Always with a text label on navigation. No stock icon packs and no emoji anywhere in the UI. App icons: `app/favicon.ico` (16/32/48), `app/apple-icon.png`, `public/brand/` (192, 512, maskable 512), all exported from `app/icon.svg`.
6. **Motion and states.** Pressable surfaces and buttons scale to 0.98 on press, sections rise in one after another (`rise-in`, `--i`),
   the balance counts up to a new value, a slow light sweep crosses the balance card and checkout header (`sheen`), the home page's
   ledger ticker scrolls (`ticker`), and all of it stops under reduced motion. Tab changes are instant. Every buyer view has loading, empty, error and signed-out states.
