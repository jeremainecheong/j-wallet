# J-Wallet design notes

Direction for the web app, written before the oil-ui pass (2026-12-06). Read this before changing a screen.

1. **Who and where.** Buyers check a balance and pay in one tap on a phone (390 px is the primary viewport). Merchants and ops
   work at a desk (1440 px) scanning tables.
2. **Protagonist.** Wallet: the balance and four actions under it. Checkout: the amount and the Pay button, which stays in reach
   on a phone. Dashboard: the orders table. Ops: the exception queue.
3. **Baseline and deviation.** Consumer pay apps (a pocket wallet with a tab bar, cards beside the balance, one-tap checkout).
   The first pass was too quiet, so the brand now carries the hero moments.
4. **Direction.** "Bright pocket wallet": near-neutral base with a faint brand wash at the top, white surfaces separated by
   space rather than borders, and the indigo-to-violet brand gradient (`bg-brand`) on the hero only: the balance card, the
   sign-in welcome and the checkout preview. Quick actions and activity icons get their own soft tints; merchants get a stable
   colour from their name (`MerchantAvatar`). Console screens keep faint lines because they are dense tables.
5. **Type, colour, key visual.** Geist for everything, Geist Mono only for ids. Amounts use tabular figures: 46 px balance,
   42 px amount due, 14-16 px body, nothing under 12 px. Colours: `bg-brand` for hero surfaces, `--primary` for actions,
   `--success` / `--warning` / `--destructive` for money states only. Logo: `LogoMark`, a lowercase j whose dot is a coin, on
   the brand gradient (also `app/icon.svg`). Icons: lucide, always with a text label on navigation.
6. **Motion and states.** Pressable surfaces scale to 0.98 on press, sections rise in one after another (`rise-in`, `--i`),
   the balance counts up to a new value, and all of it stops under reduced motion. Tab changes are instant. Every buyer view has loading, empty, error and signed-out states.
