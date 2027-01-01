# jwallet design notes

Direction for the web app, since the sage redesign (2027-01-01). The brand guide
holds the colours, type and logo; this file says how the app uses them.
Read it before changing a screen.

1. **Who and where.** Buyers check a balance and pay in one tap on a phone (390 px is the primary viewport). Merchants and ops
   work at a desk (1440 px) scanning tables.
2. **Protagonist.** Wallet: the balance and four actions under it. Checkout: the amount and the Pay button, which stays in reach
   on a phone. Dashboard: the orders table. Ops: the exception queue.
3. **Baseline and deviation.** Consumer pay apps (a wallet with a tab bar, cards beside the balance, one-tap checkout), but the wallet
   is a wallet: leather, stitching, and cards that look like cards. What was tried and dropped on the way: green and gold, plain
   black and white (too simple), silver coins (read as crypto), white and empty pages, a felt pocket
   (said little about wallets or payments), and a site all in burgundy (unbalanced and hard to use).
4. **Direction.** White pages with one large thing on each, and three colours that each have a job. **Sage** is the brand: the logo, the one filled
   button (in the header as well; black only marks the chosen one of several), pale panels (`bg-vault`). **Navy** is for what a page is about: at most one block of it (`bg-navy` with `dark` beside it). Inside the
   dashboard and the till `bg-vault` is that block (`navy-panels`), so use `bg-accent` there for a pale panel. **Pale yellow** (`#f7e8ae`, "butter") is the
   spark: a reward, a note, the bar that counts. It is always flat, with ink or navy on it and never sage words. Sage and yellow alone look like the green
   and gold that was turned down; navy or white has to be there too. Nothing else brings in a hue except the shops' own cards and marks.
   Before a page is done: is there one large thing, is there at most one navy block, is most of it white?
   Ground: pages where the picture is in daylight (`/`, and every page with a `PictureTop`) hold `AlwaysLight`; everything else has a dark theme too.
   The wallet lies on `wallet-ground`, white with a breath of sage. Corners are 28 px for panels, 20 px for photographs, 14 px for fields, and buttons are
   pills. A shadow means that something floats: a menu, a sheet, a card in the wallet.
   Leather (`components/wallet`, `bg-brand`) is the wallet's and only the wallet's: Home, Cards, the last known balance, and two places that show
   the wallet itself: the foot of every public page (`components/site/Foot`, its pocket with the name pressed in) and the empty one of a page that is
   not there (`EmptyPocket`). It is a middle sage, so the words on it are ink and its button is `#2c4033`. The token `--gold` is what stands out on a
   panel; its name is history.
5. **Type, colour, key visual.** Titles and large amounts are in Jwallet Display, a face of our own, drawn from nothing in `design/type`. Its dots are plain and round: the flap is the dot in the logo and nowhere else, because a flap on every dot is too much. So the name is never typed as a logo, it is always the drawing. `font-display` and `font-figure` set the face: weight 700, no tightening,
   because the spacing is in the letters, and figures of equal width in amounts. It has one axis, weight from 600 to 800, and the accents of Western,
   Central and Northern Europe. The file is in `public/fonts` and not in `app`, because the emails fetch it from there too (`ruby/mailer`). What is read, and everything under 18 px, is Hanken Grotesk; Geist Mono only for ids. Sentence
   case everywhere, no small capitals, and nothing under 14 px (`text-xs` is 14 px here). `--success` / `--warning` / `--destructive` are for money states only. Shops' own cards keep their own colours
   (`lib/shopLook.ts`). Pictures are of three kinds: one 3D scene of the wallet at the moment of paying (`design/paying`), shops and counters in
   daylight (`public/art/photos`), and single leather objects without a ground (`public/art/objects`). They are generated, so the people in them are
   nobody: never beside a name or a quote, never called a customer, staff or a real shop. `alt=""` unless the picture shows something the words do not.
   The same picture never opens two pages. The only gradients are the folds on our own card.
   Logo: our name in our own letters, with "Flap", a wallet reduced to one shape and one curve, as the dot on its j.
   The name stands by itself (`Lockup`), never with a second symbol beside it; where there is no room for a name the symbol stands alone, white on
   its sage tile (`LogoMark`). Sage on light, white on sage, navy, dark pages and dark pictures, never black or yellow (`--logo`), flat, never with a
   gradient. Under the pointer the dot hops and its lid opens once. Icons: our own set, drawn by hand and not put together from basic shapes.
   Small set, `components/icons.tsx`: 24 grid, filled outlines and never plain strokes. Bodies are lit from the top left, so a line is
   about 1.3 on the light side and 2.2 in shadow; open strokes follow a slanted nib with flat ends; one solid detail
   anchors most drawings. Use them at 16, 20 or 24 px, always with a text label on navigation. The drawings live in `design/icons` (`glyphs.py`); `build.py` there
   writes the outlines. Large set, `ArtIcon` in `components/art-icons.tsx`: the leather objects, for empty states, results and sign-in, one per view
   and never beside a row of text. No stock icon packs and no emoji anywhere in the UI. The logo, favicon, app icons
   (`app/`, `public/brand/`) and sharing image come from `design/icons/appicon.py` through the same `build.py`.
6. **Voice.** The public pages (`/`, `/pricing`) talk to one reader: the owner of a shop, whatever it sells. No trade is singled out: examples come
   from different kinds of shops, never all from one. One idea comes first and
   has to be clear in five seconds, in the launch film's words: big chain loyalty, for every shop. Under it, how: turn
   first-time customers into regulars, with a stamp card built into paying. The film (`public/film`, `components/home/Film`) loads nothing until someone
   presses play, and always plays with sound. Lower fees come second, as
   what pays for part of the reward. Nobody is ever told to load money first: every way of paying earns, someone new keeps theirs with an email, and a balance is a choice
   regulars make. Say what the app does
   and nothing more: no invented customers, ratings or certificates, and say it when a card service would be cheaper. Never how it is built (no
   ledger, idempotency, reconciliation or webhook talk there). Prices come from `lib/pricing.ts`, which a test holds to what core charges, and
   reward sums from `lib/rewards.ts`. Ops is internal and is not linked from the home page.
7. **Motion and states.** Something moves because it was touched, because it arrived, or because it is the answer to what was just done; never to fill a
   page. One curve for what arrives (`--ease-out-expo`), a faster one for what leaves. A press answers within 100 ms, a small control takes up to
   240, a panel up to 420, a picture up to 900, and a celebration happens once, with few pieces, in under two seconds (`lib/motion/burst`).
   The news comes first and the show after it: a page says "Paid" the moment it is, with the way on beside it, and nobody waits for movement to
   end. A press while one page slides into the next ends the slide and counts (`lib/motion/slides`). Every press that asks the server shows at once
   that it is at work (`SubmitButton` for a form with nothing else to say). In the demo a wait
   also has an end (`lib/within`): after eight seconds without a word from the server the page says so and offers to try again, or plays a recording.
   When nobody answers, nothing is lost. A page waits for the connection and goes on by itself (`components/app/Lost`). A form, which asks through
   `useAction`, `useToastAction` or `sendForm` (`lib/reach`), keeps what was typed and goes out again only when somebody presses: a refund must not
   follow minutes after its owner gave up on it (`lib/sentOnce`). "It will not happen twice" is said only by a form that carries a key.
   Everything is a step away from still: nothing runs off screen, and under reduced motion (`lib/motion/calm`, `motion-reduce:`) what moved fades or
   is simply there. The pieces, in `app/motion.css`, `components/motion` and `lib/motion`: `Pointer` (what leans or turns to the pointer), `Lit` (light
   that follows it over leather), `Page` (one page gives way to the next), `RollingMoney`, `PaidTick`, `fly` (a thing goes where it was put),
   `post` (money or a letter leaves in an envelope), `PutAway` (the shop's card drops into the wallet). Use one of these before writing another.
   Tab changes are instant. Every buyer view has loading, empty, error and signed-out states.
8. **Marks.** A shop is its `ShopMark`: its own drawing or first letter on a tile in its own colours, the same on every screen, and its card
   in the wallet wears the same colours. A person is a `Coin` (the name is history): their first letter on a sage, navy or pale yellow tile, always the
   same one for the same name. No other avatars.
9. **Touch.** Amounts that change roll (`RollingMoney`), trends can be scrubbed by finger, mouse or arrow keys (`TrendChart`), and dialogs are
   bottom sheets on a phone. A small link beside a field still gets 32 px to press (`min-h-8 -my-1.5`). The Pay button stays at the foot of a phone,
   and what goes on underneath fades out above it (`pay-bar`). Money still on its way from a bank is always shown with its amount and its
   day, next to what is usable now; bank before card is a default, never a pop-up. Notes, menus and lists are the size of everything
   else, with rows a thumb can hit, and stay 12 px away from the edge of the screen (`app/notes.css`).
10. **Speed.** The first screen's reads start in the HTML (`EarlyFetch`), dialogs load when first needed, and only the two
    faces every page opens with are preloaded. Fonts are split by alphabet, and code few visits need (the theme menu, dialogs, the quick menu) waits for a click.
    What a page opens with is there from the first paint and may only move into its place (`rise-in`, `stagger-in`): a browser counts what fades in
    as shown when the fading is over. Fading is for what comes after a press (`appear`). Its largest picture is asked for first (`first` on `Photo`).
    What arrives later has its room kept (`DockRoom`, skeletons as high as what replaces them), so nothing jumps. Light or dark is put on once
    (`lib/theme`), because that restyles every element, and what writes amounts and dates is kept (`lib/writers`), because making one costs
    more than the rest of its row. On a phone with a slow connection a public page scores 95 and more of 100 in Lighthouse.
11. **Email.** A strip of the wallet's leather with the logo on top, in `ruby/mailer`, then a white sheet: a tight title, the big amount, plain rows
    and one sage pill button. System fonts carry the body because mail apps drop web fonts. `/inbox` shows every email the demo sent.
12. **Objects.** A page that has room shows the thing it is about, and the thing does what it does in life. They are drawn in the page where they carry
    the reader's own words or figures, and modelled (`design/paying`, `public/art/demo`, `public/art/objects`) where they do not. At most one a page, never
    in front of what the page is for, and on a phone only where it does not push that down. One whose edge lies over something else lets a press
    through (`pointer-events: none`), see-through or not, and its shadow is in the picture, not a CSS filter: Safari cuts that off at the edge
    of a picture that moves. The wallet is leather (`components/wallet`): shop cards stand in it on the home view (`LeatherWallet`), saved bank cards on
    the cards view (`SavedCards`), and a card is pulled out to act on it. Paying drops the shop's card into it (`PutAway`) and prints the
    receipt. Money that moved has a paper receipt (`ReceiptPaper`, `receipt-paper`), white in both themes, that comes out of a printer with a torn end.
    Ink on paper (`rubber`) is a rubber stamp: Paid, Accepted, Picked up. It is said once, in words, and always beside the same word in plain text.
    The others: an envelope (`components/motion/Envelope`) for a gift that is opened and for money or a letter that leaves, a desk calendar for the next
    planned payment, a stack of sheets for statements, a torn bill for a split one, your own card on the account page, a paper bag for an order
    (`OrderBag`), a door sign for open and closed (`DoorSign`), a notebook for help. Bank card brands are named in type on our own card
    stocks (`CardBrand`), never with a network's logo or colours.
13. **Quick send** lists only people the buyer has paid, never people who only sent money in, and shows the whole address when two
    share a name, so a lookalike address cannot put itself one tap away.
    Requests follow the same rule: someone the buyer paid before is paid from the list, a first request opens on its own page
    with a warning, Decline and Block. The asker takes the odd cents of an even split, and `/requests/<id>` works signed out.
14. **Home is playable.** Pay on the hero phone and the shop's stamp lands; two more taps fill the card and the next one is free
    (`StampPhone`, sample money kept on the page, the app's own reward sums). `FreeOne` works out what the free one costs in the reader's prices,
    `TryDemo` walks into the demo in one click, and the sellers' chart can be scrubbed. Clip with `overflow-clip`, not `overflow-hidden`,
    around anything focusable: a hidden box still scrolls when something inside it takes focus.
15. **Consoles.** One navy panel leads a page about money with the figure that matters and its chart (`components/merchant/Stage`), and the brightest
    bar is the one that counts; the list follows. A page that is a list to work through (invoices, tax, disputes) has its figure on white between two
    lines instead (`Tally`), and a page that is a tool has no figure at all. Never a row of equal stat boxes. Orders are found by tab, by typing, or from anywhere with Cmd+K (`CommandMenu`). Operations lists the oldest
    problem first, says what it means in a sentence, and opens the evidence in place. Say when a figure covers only the latest orders.
    A payout is shown as the sum it is, top to bottom, then every order in it: an owner is holding it against a bank statement.
    Our own staff pages (`components/ops/parts.tsx`) have no navy at all: a sage line across the very top, white, and what waits as one large figure
    beside the title (`OpsHead`). The facts are on the left and what can be done about them stays in view on the right (`FactsAndDecision`).
16. **Docs.** `/docs` is ink on white: tight page titles, plain text, and code on navy panels in both themes, shaded only by weight
    and tone (`lib/docs/highlight.ts`). Copy may be technical here. Reference pages come from `public/openapi.json`; guides use
    `components/docs/prose.tsx`. One language choice follows the reader through every sample.
17. **Payment links.** The link is the checkout: item, amount, card form and Pay on one phone screen, with signing in offered below and
    never in the way. The poster (`/pay/<code>/poster`) is a sheet of dark ink on white in both themes: shop, item, price, code, address. A QR
    code is always drawn dark on white with its quiet margin (`components/links/QrImage`), and never with a logo over it.
18. **Billing** answers "what would this cost me?" before it asks for a choice: the sales slider prices every plan with its fees, and the
    lowest one is outlined even when it is not the one on sale or in use. The plan in force is the navy panel, like a balance.
19. **On a phone.** Scan sits in the middle of the bar, because paying a shop is what the phone is for. A figure that may be old is grey,
    called "Last known balance" and carries its time; it is never shown as the balance. Offline, one dark bar says nothing can be paid,
    and an error after Pay or Send says "nothing was sent" only when that is certain, else that it may have gone through
    (`lib/app/unsent.ts`). We offer the home screen once, below something that already went well, and "Not now" holds for 60 days.
    The lock screen covers everything and never says whose wallet it is; an emailed code is always one tap away.
    We ask about notifications only while someone is waiting for money, or when a shop has made a sale, never on arrival; "Not now" holds
    for 60 days. A notification says what happened, not how much or who, until its reader chooses otherwise.
20. **Till.** One slim bar, then all the room for ringing up: tiles with the item's photograph, its name and its price, the sale beside them on a
    tablet and under a thumb on a phone, one Charge button. A sale turns the screen navy with its code on white, because the customer is a step away.
    Paid turns the whole screen sage (`bg-paid`) with the tick, readable from across a counter, and nothing else in the till looks like that.
    Only jwallet's answer, or the number from a paid customer's phone, shows it. Without a connection the till says it cannot see
    the payment and not to hand anything over. Tips start at "No tip", the same size as the rest, and nothing is suggested by weight or colour.
21. **Payouts.** The balance panel carries the only filled button on the page, Pay out now, white on navy, and when it cannot be used the reason stands
    beside it. The dialog starts with everything that is ready, shows what leaves, the fee and what reaches the bank before the button, and the
    button repeats the last figure. Standard and free is chosen until the shop picks Instant. A payout then has one line of steps with
    times (`PayoutProgress`) and the page follows it by itself.
22. **Rewards** are the shop's mark again. A stamp card (`components/rewards/StampCard`) is a row of empty places that fill with that
    mark; the next one is outlined until the purchase is made, then stamped, and the last place is the reward. Cash back is one
    big amount. The offer is one plain sentence (`offerText`), the same in the wallet, at checkout and in the shop's setup, where
    the preview is the real card. Next to it stands what a round costs the shop, by card and from a balance.
    The wallet opens with a row of them, one card per shop, ready ones first, as money to spend there. Someone who paid without an account
    keeps what they earned on the paid screen: one field, one button (`PaidReward`). When a reward covers everything the button says
    "Get it free" and the receipt is stamped "On us".
23. **Several people, several tills.** The till locks to a wall of names, then four digits: two taps and a PIN between one
    person and the next, and the sale in progress is still there. It locks itself after five minutes untouched, never while a customer is
    paying. A shop without staff or locations sees none of it.
24. **Savings.** A pot has a colour of its own, by the order they were made, and fills with it as it nears its goal (`components/savings/PotLiquid`), full
    only when the goal is reached. What is in it moves a little when it is poured in or stirred with the pointer, and then lies still. The figure is always what the pot holds, and the line under it says what is left and by when.
    Being behind is a number ("$42 a week from now"), never red. Taking money out is as easy as putting it in, and nothing asks why.
    Nothing here mentions interest or growth.
25. **Products.** One list for the till and the store (`components/products`). An item needs a name and a price; photo, heading, options and a
    count wait below. Options are rows of pills with the usual one already chosen, so a sale is still two taps. "3 left" shows from
    five down, sold out is a flat pale tile that stays in its place, and anyone who sells may say how many are left, because they stand at the shelf.
26. **On other people's websites** we are a guest. The buy button (`public/embed/v1.js`) takes the page's typeface, and its colours and corners
    if the page sets them; ours is only the small Flap beside the words. The checkout opens over the page with the shop's mark and the amount on top and our
    form under it, a sheet from below on a phone, with one close button and nothing that leads away. It never knows who is signed in:
    paying from a balance happens in a window of ours. `/demo/website` is a shop's own site, on purpose nothing like jwallet.
27. **Subscriptions.** A plan is a pass in the shop's colours with its mark (`components/subscriptions/Pass`), the same card when joining, in the
    wallet and on its own page, and its last line always says what happens next and when. Before the button stands everything agreed
    to: what is taken today, what comes after, and that it ends in one step. Ending is one dialog, says what is kept and until when, and
    offers no discount and asks no reason. What a plan includes ("8 classes a month") is used at the counter: the button asks once whether you
    are there, then the phone turns into one screen with a running clock and four large digits, and the till shows the same digits by
    itself. A picture has no running clock and its number is already crossed off. An overdue payment is said in plain words with one button to put it right. The shop sees what
    comes in each month first, then who needs a word. Switching plans is one dialog that reads like a receipt: the new price, what was not
    used taken off, and today's amount, which is also on the button.
28. **First screens.** A new shop's dashboard is not an empty table but its own mark and three steps (`components/merchant/FirstSteps`), ticked as
    they are done. A wallet that has never paid a shop shows the empty card and the scanner (`FirstVisit`).
29. **Invoices** are paper: white in both themes, ink, hairlines, the total as the heaviest line, and the same sheet in the editor, on the
    customer's page, in print and in the PDF (`InvoicePaper`, `lib/invoices/pdf.ts`). The shop writes on the left and sees the sheet
    on the right, saved as they type; sending is the one step that asks. The customer sees what to pay now first and the sheet below it,
    and the deposit is never shown as the whole. Late is said once, in words and the status dot, without red across the page. Its end is
    stamped on it, leaning: green for Paid and Accepted, red for the rest. The PDF has the shop's mark, our letters and the stamp too;
    the marks are drawn once, in `lib/shopMarks.ts`. `design/type/build.py` makes the letters for both kinds of PDF with the font. A
    name in letters the PDF's font lacks is printed from the page instead.
30. **Planned payments.** Paying later is not another form: Send and Put in have one line, When, that says Now until it is changed. Then
    the date field opens under it and one sentence reads the plan back ("Every other Friday, at 9 in the morning"). Home shows the next
    three under Coming up and nothing at all when there are none. A plan that did not go through says why in its own row. Skip, pause
    and stop are one tap away and always named by what they do.
31. **Spending.** One month at a time, chosen by tapping its bar; the big figure is that month's. This month is never called better or
    worse than the last until it is over or already ahead. A budget is one thin bar and what is left of it. Past its end it turns to the
    warning tone and says by how much, and nothing else changes: a budget keeps count, it does not scold or stop a payment.
32. **Finding and keeping.** Search answers from what is on the screen at once, then from the whole history a moment later; the count says
    "20+" while there may be more, and looking further back is one button. A statement is dark ink on white paper under our logo: four figures
    on one pale sheet, then every line with the balance after it. What a card paid is in grey, because it never touched the balance.
33. **Customers** are people first: a tile with their letter, a first name and how often they come, never a table of contact details. Someone who has not
    agreed is a pale tile and six letters, with the same figures, so a shop can still look after them without knowing who they are.
    Their page says what they bought, with its whole price and how it was paid, and never only an order number.
    The question comes once, after Paid, with both answers the same size; "No thanks" is kept and never asked again. The way out is one
    tap in the email (`/stop/<code>` acts at once and offers Undo) and one switch in the wallet. Writing shows the email as it will
    arrive, says how many people get it before the button does, and asks once more. What followed is counted as "came in within
    14 days", never as earned by the message: some would have come anyway. Whether first-timers
    return gets its own card: one percentage, the people behind it, and a bar per month that stays pale until everybody in it has had 30 days.
34. **Reports.** Sales stand on top of the same stretch before: a full line now, a thin broken one then, never a second colour. The
    costs hang under the sales like steps down to "You keep", so the sum can be checked by eye. Busy hours are one sage, darker for more.
    Filters live in the address. Every chart has its figures as text on the same page, and every file adds up to what the page says.
    A statement is one sum from what was held to what is held, ready to print, with no panel above it. The books say first whether the
    file is ready and what is missing, then what will land in which account, before anyone brings it into Xero or QuickBooks.
    The email says one period and one sum, then five or six rows, and leads to the same figures on the page.
35. **Status page.** One large sentence says how things are, with a pale yellow label when something is not right, and "We cannot tell right now" is one
    of its answers. Below it, a sage bar for every day: colour only on days with trouble, and an empty bar for a day nobody measured. Uptime is cut off, never
    rounded up. What went wrong is told in full, in the words a customer would use.
36. **The online store** is the shop's window: its picture, whether it is open and when an order could be ready, then what it sells.
    Items are photographed one at a time on the same pale ground (`--shelf`), so a picture has no edge, and an item without one is just its
    words, never an empty frame. The basket is one bar at the thumb. Ordering asks for a name to call out and nothing else that is
    required. An order is a number short enough to shout, K47, and its page says one thing at a time: being made, ready, collected.
    Staff see only paid orders, soonest first, with one large button each for the next step and Undo instead of a question. Settings
    say what is still missing before the store can open, and opening it is its own button, never a side effect of saving.
37. **Prepaid deals.** A deal is always one sentence with both numbers, "Pay $50, get $55", never a percentage. The word is "deal" where one is
    sold and "Prepaid" where the money waits. Money for one shop never adds to the balance: it stands beside the shop's mark as "to spend
    here". Next to every offer stands that it never runs out, and the shop's setup says it is paid as customers spend. While
    paying, one deal at most: the cheapest that covers what is left to pay, below the ways to pay and never above them.
38. **Gift cards.** The card is an object: the shop's colours, a ribbon with the shop's mark for its knot, the amount set large, then who it is for and what they wrote,
    and it fills in while the buyer types. The page that opens one says first what it is worth, then one button, Save to your wallet, and
    only then the code. The word is "gift card" everywhere; "prepaid" and "code" never stand in for it. The shop sees the last four
    letters, never the whole code. A picture of the link in a chat says whose card it is and never how much.
39. **The engine page** (`/demo/engine`) is for people who build software, so it may name techniques. The ring draws payments that
    really happened, each a line that stays, and the total in the middle is read from the database, never assumed. A figure measured on
    this server stands with the burst; one from elsewhere stands on the engineering page with the machine and the command. Limits
    speak like a person: "You have had a few", and the latest burst stays to look at.
40. **The sealed record.** What it proves is said in the reader's words: "It is in the sealed record", "The record still says what it said". The
    words seal and record carry it; hash, tree, root and signature stay in the docs. Checking is always the reader's own act on their own
    device, so nothing is ticked before their device has worked it out, and an answer that did not come is "nothing checked", never a warning
    about the payment. A failed check is plain and calm, says what to keep, and hands it over as a file. The public page lets people cheat on
    eight invented payments; what no longer fits turns coral. Say what it cannot do next to what it can.
41. **The front door** (`/demo`) has one button, Start, and under it the four things it leads through, so that a visitor with one minute
    knows where to begin and how long it takes. Everything else is below that, in two plain lists: be somebody in the app, or see how
    it is made. The tour through the app, Follow one sale, is one of them. Its guide card names whose eyes the page is seen through,
    in one title and one sentence, and has one button. It never points at things or dims the page, it steps aside for the page's own
    buttons, and it can be left at any moment and picked up again. A visitor's own payment moves it on; nothing is paid for them.
42. **The move page** (`/demo/move`) replays a real run and says so before it starts, with the machine and the day. Time is slowed where
    the switch happens and the clock shows the run's own time, so that nobody takes the film's speed for the real one. Every dot is a
    payment that happened; what waited is drawn longer, never hidden.
43. **The books in words.** The back office reads whose account it is, then what the account is for, "Settling, ready in a few days".
    Out comes before in, and the two sums stand under every entry. Numbers and account names are one click away.
44. **The guided way** (`/demo/start`). One thing to do on each screen: a title, one or two sentences, one button, and the picture it
    changes. The button stays where it is and becomes the way on. What came of it is the new title, a figure where there is one
    ("Paid in 272 ms."), and the sentence under it says what that shows. It stands there as soon as it is true, while the picture still plays. Nothing starts before it is pressed, everything can be skipped, and
    the long version is one quiet link. On a phone the words are a card at the bottom and the picture is above it. A new step has to
    show something that can be seen happening; if it needs explaining first, it belongs on a page of its own.
45. **The map** (top of `/engineering`) shows only parts that are running, with the logo of what they are made with, and lights them up as one real
    payment passes. Times are what the parts reported or the rows they left; a part that said nothing stays dark. Whose payment it is
    always stands beside it: yours, another visitor's, or a recorded one with its day. A part that cannot say what it had says that when pressed.
46. **The engineering page** (`/engineering`) is the one public page about how jwallet works inside; the shop's and customer's pages only
    link to it from the footer. Under the map it is white, with hairlines and no boxes. Each story has the same parts in the same places: the
    trouble in two or three sentences, what we did, one thing to try if there is one, and across from it a picture with its measured result.
    The picture is drawn from the test's own numbers, in ink and grey, with the figures written on it; if there is nothing true to draw, the
    story is not ready. What missed its target is said there too. How it was measured opens under the figure, and every borrowed idea names who
    wrote it.
47. **Feature switches** (`/features`). One large line says who has the feature in words, "On at 10% of shops", never a percentage alone, and
    has one button: off for everyone. Every button says what stops and what goes on before it does anything. What a shop is told is one plain
    notice on that feature's own page: that we paused it, and what still works.
48. **Follow the stolen money** (`/demo/thief`). One button, five people below each other, and the money on its way down. Beside every transfer
    stands what the check really gave it, so that "0 of 60 points" three times makes the point by itself. Whoever has the money is the bright
    coin. Flink sits apart, joined to what it has seen, and turns white when it knows. The time is the one that was measured. The thief is
    never made funny, and the page never says fraud is solved.
49. **Race two ledgers** (`/demo/race`). Two fields of dots, one for the database and one for our own ledger, filling at the speed of a real run. Nothing is sped up or slowed
    down: waiting for the second one is the point, and there is a way to skip it. It is always a recording, so the page says so and names the day before anybody presses the button.
    The figure at the end is worked out from the recording, and stands next to what it does not mean: jwallet itself would not become that much faster.
50. **Lose a whole region** (`/demo/region`). A map of dots with three places on it, where they really are. Yellow is the one that leads, a dashed ring the one that is lost, and a ring
    goes out for everybody who is told yes. Under it a line for each of them, so that the hole is seen before its length is read. Every choice plays a run of its own at its real speed. The page
    says, before and after, that the regions were simulated on one machine.
51. **Large text.** Somebody who has set text to double size on a phone gets the `big-text:` variant (a screen narrower than 18rem). Headings and
    amounts are then sized by the screen (`vw`), because they are large already and their longest word has to fit. Buttons may take two lines, columns
    go under each other, a panel that floats over a demo comes after it instead, and a long name in a header gives way to a short one. No page scrolls
    sideways, and nothing that matters is cut off.
52. **Cursors** (`app/cursors.css`, drawn in `design/cursors`) are ours for a mouse: an arrow, a hand, a card over a card, a stamp where a stamp can be
    given, a play button over a film. The browser moves them itself, so they never lag. A field to type in keeps the system's, and so does everybody who
    asked for more contrast or chose their own colours. Nothing ever follows the pointer instead of it.
53. **Words on photographs.** A public page may open with its title on the picture (`PictureTop` with `on`): only on the calm part of it, in ink on
    daylight, and the picture is chosen for that part. If the words need a dark veil to be read, the picture is the wrong one.
54. **The thing on the counter** (`/demo`, `components/demo/Thing`). Each of the four ways in has one modelled object that does its part when it is
    touched: the reader takes a card, the spike takes slips, the book stays locked, the shop moves house. They were made in parts so that they can
    move, and every one is still a picture of itself with nothing moving.
55. **On a tablet** (768 to 1200 px), which is neither a small desk nor a large phone. The sidebar of the dashboard and of the staff pages comes at 1024 px.
    It takes its share of the page, so columns beside each other wait until 1280 px there (`xl:`, never `lg:`). On the homepage the whole scene lies
    at the foot with the words above it, and it fills the page only from 8:5 on. The till keeps one line of bar: it lets go of names first and never of a button.
    Every page is looked at in 1024 by 768 and in 820 by 1180: no words on other words, and nothing scrolls sideways. A list of payments goes by
    its own room and not by the screen's (`@3xl:` and `@max-3xl:` inside a `Table`): under 768 px it takes two lines a row and loses nothing.
56. **On paper** there is no dark theme and no panel: everything is dark ink on white, and a navy block is the sheet itself with its bars and dots in
    colour. Shop marks and people's tiles keep their colours too. Buttons are left out, because nobody can press them there, and a filter is a plain
    label that says what the sheet is about. What leaves our hands (a statement, a poster) has the logo on it, in sage; an invoice has the shop's mark
    instead. A statement of a month fits on one sheet.
57. **On a phone held sideways** (the `sideways:` variant: 640 to 1023 px wide and at most 512 px high) there is room for two things beside each
    other and none for one above the other. The words of the tour and of the demos stand beside the show and never over it, and a picture that
    tells what a page is about stands beside its words. On a phone held upright the show comes into view after the press (`components/map/useFollow`).
58. **Opened again.** The last pages are kept with all that was typed on them. The browser's back button shows them as they were left, and so does a
    link from one thing back to its list (`BackTo`), with the same search and in the same place. Any other link opens an empty form and a closed
    window: a page with a form lies in `Afresh`. What worked is said as the answer comes (`useToastAction`), so it is said once, and a page whose
    work is done is replaced by the next one, so that nobody goes back to it.
59. **From a press to the next page.** The menu and the views above a list light up with the press (`useHere`, `Tabs`), and the page before stays until
    the next one is there, whole. That is a tenth of a second or two, so everything a page has to ask for lies in `Soon` and not in a bare
    `Suspense`: grey boxes only stand in after half a second, and they come in softly, so nothing ever flashes. From a quarter of a second on a thin
    line runs along the top (`Going`). A button that leads on stays busy until the next page is there: `router.push` and what makes it free again go
    in one `startTransition`. A view that fetches what it shows, like the days at the till, does the same with `useLate`. A page that looks for news
    by itself does it with `useFreshen`: `router.refresh()` forgets what was fetched ahead, and every look would ask for each page of the menu again.
