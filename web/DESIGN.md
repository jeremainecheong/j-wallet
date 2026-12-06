# J-Wallet design notes

Direction for the web app, written before the oil-ui pass (2026-12-06). Read this before changing a screen.

1. **Who and where.** Buyers check a balance and pay in one tap on a phone (390 px is the primary viewport). Merchants and ops
   work at a desk (1440 px) scanning tables.
2. **Protagonist.** Wallet: the balance and four actions under it. Checkout: the amount and the Pay button, which stays in reach
   on a phone. Dashboard: the orders table. Ops: the exception queue.
3. **Baseline and deviation.** Consumer pay apps (a pocket wallet with a tab bar, cards beside the balance, one-tap checkout).
   We deviate by staying quiet: an ink balance surface instead of a loud gradient, so money amounts carry the page.
4. **Direction.** "Calm pocket wallet": near-neutral base, white surfaces separated by space rather than borders on buyer
   screens, one indigo accent reserved for the primary action and the selected state. Console screens keep faint lines because
   they are dense tables.
5. **Type, colour, key visual.** Geist for everything, Geist Mono only for ids. Amounts use tabular figures: 44 px balance,
   36 px amount due, 14-16 px body, nothing under 12 px. Colours: ink surface `--wallet` for the balance, `--primary` for actions,
   `--success` / `--warning` / `--destructive` for money states only. Icons: lucide at 1.75 stroke, always with a text label
   on navigation.
6. **Motion and states.** Pressable surfaces scale to 0.98 on press, tab changes are instant, nothing animates on load beyond
   the skeleton. Every buyer view has loading, empty, error and signed-out states.
