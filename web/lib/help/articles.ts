// The help centre. Say what a person sees and what to do, in the order they do it.
// [words](/path) is a link. Numbers that core enforces come from the lists the app itself shows.
import { TIER_LIMITS } from "@/lib/identity";
import { formatMoney } from "@/lib/money";
import { cents, INSTANT_PAYOUT } from "@/lib/pricing";

export type Block = string | { heading: string } | { steps: string[] } | { list: string[] } | { note: string };
export type Audience = "customers" | "shops";
export type Article = {
  slug: string;
  audience: Audience;
  section: string;
  title: string;
  summary: string;
  body: Block[];
  // What people call it when they do not know our word for it.
  also?: string;
};

const usd = (minor: string | null) => (minor === null ? "no limit" : formatMoney({ amountMinor: minor, currency: "USD" }).replace(/\.00$/, ""));
const { UNVERIFIED, BASIC, VERIFIED } = TIER_LIMITS;

export const ARTICLES: Article[] = [
  // ---- customers ----
  {
    slug: "sign-in-code",
    audience: "customers",
    section: "Signing in",
    title: "My sign-in code did not arrive",
    summary: "Where to look, and how many times you can ask.",
    also: "login otp email password locked out cannot sign in",
    body: [
      "We email you a six-digit code each time you sign in. There is no password. It usually arrives within a few seconds.",
      {
        steps: [
          "Look in your spam or promotions folder for an email from jwallet. The code is in its title.",
          "Check that you typed the address you signed up with. We answer the same way whether or not an address has a wallet, so a typing mistake does not show an error.",
          "Ask for a new code. It replaces the old one, which stops working once a newer one is used.",
        ],
      },
      "A code works once and for ten minutes. You can ask for five in fifteen minutes. After that, wait a quarter of an hour.",
      { note: "We never call, text or email you to ask for a code. Anyone who does wants to get into your wallet." },
      "If emails from us do not arrive at all, see whether [emails are late for everyone](/status).",
    ],
  },
  {
    slug: "quick-unlock",
    audience: "customers",
    section: "Signing in",
    title: "Open your wallet with your face or finger",
    summary: "Skip the code on a device that is yours.",
    also: "passkey biometrics face id touch id fingerprint faster",
    body: [
      {
        steps: [
          "Open your wallet and choose [Account](/wallet?view=account).",
          "Under Quick unlock, turn it on. Your phone or computer asks for your face, finger or screen lock.",
          "From then on that device opens your wallet the same way.",
        ],
      },
      "Your wallet locks after five minutes without use, and you stay signed in for 30 days. Your face and fingerprint never leave your device. We only keep a key that proves it is the same device.",
      "Lost the device? Sign in with a code somewhere else, remove it under Quick unlock, then choose Sign out of all devices.",
    ],
  },
  {
    slug: "your-data",
    audience: "customers",
    section: "Your account",
    title: "Download your data",
    summary: "One file with everything we hold about you.",
    also: "privacy gdpr export copy personal information access request",
    body: [
      {
        steps: [
          "Open your wallet and choose [Account](/wallet?view=account).",
          "Under Your data, choose Download your data. We email you a code, to be sure that it is you.",
          "Enter the code. The file downloads at once.",
        ],
      },
      "It holds your details, balance, payments, refunds, transfers, requests, rewards, cards and banks as we know them, the emails we sent, what you and our support team wrote, and when our staff opened your account.",
      "The file is JSON, which other programs can read and any text editor can open. Keep it somewhere safe: it says a lot about you.",
      "How long we keep each kind of data is on the [privacy page](/privacy).",
    ],
  },
  {
    slug: "delete-account",
    audience: "customers",
    section: "Your account",
    title: "Delete your account",
    summary: "What goes, what stays, and how to change your mind.",
    also: "close account cancel leave remove erase gdpr forget me",
    body: [
      {
        steps: [
          "Empty your wallet. Spend the money, or [send it to someone](/help/send-money).",
          "Open [Account](/wallet?view=account) and, under Your data, choose Delete your account.",
          "Enter the code we email you. Your account is deleted two weeks later.",
        ],
      },
      "Until then everything works as before, and Keep my account on the same page calls it off. If money comes in, or a refund or dispute is still open when the two weeks are over, we wait until it is settled and tell you.",
      { heading: "What goes" },
      "Your name, email address, cards, banks, passkeys, rewards, notes, emails and messages with our support team.",
      "Gift cards and prepaid money you have not used at a shop go too, so spend those first.",
      { heading: "What stays" },
      "Records of your payments, without your name on them, because accounts have to add up. We keep who the account belonged to locked away for five years, in case a court asks.",
      "You can open a new account with the same address afterwards. It starts empty.",
    ],
  },
  {
    slug: "add-money",
    audience: "customers",
    section: "Your money",
    title: "Add money to your wallet",
    summary: "By card at once, or from your bank for free over a few days.",
    also: "top up deposit fund bank transfer pending on its way auto top-up automatic",
    body: [
      "Choose Add money in your wallet. Adding money is free whichever way you do it.",
      { heading: "By card" },
      "The money is there as soon as your bank says yes, normally within seconds.",
      { heading: "From your bank" },
      "Your bank takes about four working days to send it. Until then it shows as on its way.",
      "If your identity is checked, you can use part of it in shops at once: up to $100 the first time, and up to $500 once one bank top-up has arrived. Money your bank has not sent yet can pay a shop, but it cannot be sent to a person.",
      { heading: "Automatically" },
      "You can have your wallet refill itself from your bank when it runs low. You choose the amount, when it happens and the most it may take in 30 days. Turn it off under [Cards](/wallet?view=cards) at any time.",
    ],
  },
  {
    slug: "top-up-returned",
    audience: "customers",
    section: "Your money",
    title: "My bank took a top-up back",
    summary: "Why it happens, and what it means if you already spent the money.",
    also: "returned failed insufficient funds owe debt negative",
    body: [
      "A bank can take a payment back after it was sent, most often because there was not enough in the account that day, or the account is closed.",
      "When that happens we take the amount out of your wallet and email you. If you had already spent it, your wallet shows what you owe. The next money you add pays that first.",
      "For the 90 days after, bank top-ups are usable only once they have fully arrived. Adding money by card works as usual.",
      "If you do not recognise the account, [write to us](/help/contact?topic=wallet).",
    ],
  },
  {
    slug: "send-money",
    audience: "customers",
    section: "Your money",
    title: "Send money to someone",
    summary: "What they need, how fast it is, and how to be sure it is them.",
    also: "transfer friend pay person wrong person undo cancel mistake",
    body: [
      "Choose Send in your wallet and type the email address they use for jwallet. The money is in their wallet at once, and it costs nothing.",
      "Sending to people needs your name and country. Add them under [Account level](/wallet/verify).",
      { note: "Money you send cannot be pulled back. Send only to people you know, and check the address before you confirm." },
      { heading: "Sent to the wrong person?" },
      "Ask them to send it back, or [request it](/wallet?view=requests) from them. We cannot take money out of someone's wallet, but if you think you were tricked, [tell us](/help/contact?topic=payment) straight away.",
    ],
  },
  {
    slug: "request-and-split",
    audience: "customers",
    section: "Your money",
    title: "Ask for money or split a bill",
    summary: "Ask up to 20 people at once and see who has paid.",
    also: "request share dinner remind decline block",
    body: [
      {
        steps: [
          "Open [Requests](/wallet?view=requests) and choose to request money, or open a payment you made and split it.",
          "Type the email addresses. When a bill does not divide evenly, you cover the odd cents.",
          "Send it. They get an email and can pay with one tap.",
        ],
      },
      "A request lasts 14 days. You can remind someone three times, once a day. You can cancel at any time.",
      { heading: "Asked by someone you do not know?" },
      "Do not pay. Decline it and choose Block, and they cannot ask you again. They are not told.",
    ],
  },
  {
    slug: "limits",
    audience: "customers",
    section: "Your money",
    title: "How much I can hold, add and send",
    summary: "The limits for each account level, and how to raise yours.",
    also: "limit maximum verify identity kyc level id document",
    body: [
      "Limits depend on what we know about you.",
      {
        list: [
          `Unverified: hold up to ${usd(UNVERIFIED.maxBalanceMinor)} and add up to ${usd(UNVERIFIED.topupWindowMinor)} in 30 days. You can pay shops, but not send money to people.`,
          `Basic, once you give your name and country: hold up to ${usd(BASIC.maxBalanceMinor)}, add up to ${usd(BASIC.topupWindowMinor)} and send up to ${usd(BASIC.sendWindowMinor)} in 30 days, and up to ${usd(BASIC.maxSendMinor)} at a time.`,
          `Verified, once your identity document is checked: no limit on what you hold, add up to ${usd(VERIFIED.topupWindowMinor)} in 30 days and send up to ${usd(VERIFIED.maxSendMinor)} at a time.`,
        ],
      },
      "Raise your level under [Account level](/wallet/verify). The document check takes a few minutes and happens at Stripe, the company that handles our payments. We do not keep a picture of your document.",
    ],
  },
  {
    slug: "payment-failed",
    audience: "customers",
    section: "Paying",
    title: "My payment did not go through",
    summary: "What to check, and why you were not charged twice.",
    also: "declined card error pending twice double charge",
    body: [
      "If a payment fails, no money moves. The page says what happened, and it is safe to try again.",
      {
        list: [
          "Declined: your bank said no. It does not tell us why. Try another card, or call the number on the back of yours.",
          "Not enough in your balance: pay the rest by card at the checkout, or [add money](/help/add-money).",
          "Still waiting: some banks answer late. Leave it. It either goes through or is let go by itself.",
        ],
      },
      "You may see a declined payment as pending at your bank. That is a hold, not a charge, and your bank removes it, normally within a few days.",
      "Paying twice for the same order is not possible: once it is paid, the page only shows the receipt.",
    ],
  },
  {
    slug: "refunds",
    audience: "customers",
    section: "Paying",
    title: "Where is my refund?",
    summary: "It goes back the way you paid. How long each way takes.",
    also: "money back return cancel order",
    body: [
      "Shops give refunds, so ask the shop first. The email receipt has the order's number.",
      "Once they send it, the money goes back the way you paid:",
      {
        list: [
          "Paid from your balance: it is back in your wallet at once.",
          "Paid by card: your bank normally shows it within five to ten days. It can appear as the original payment disappearing.",
          "Paid with both: each part goes back where it came from.",
        ],
      },
      "We email you when a shop refunds you, and it shows in your [activity](/wallet?view=activity). If you have that email and ten working days have passed, ask your bank, then [write to us](/help/contact?topic=payment).",
    ],
  },
  {
    slug: "problem-with-a-purchase",
    audience: "customers",
    section: "Paying",
    title: "Something is wrong with what I bought",
    summary: "What to do when it did not come, or you did not buy it.",
    also: "dispute chargeback fraud not recognised unknown payment scam stolen",
    body: [
      "Talk to the shop first. They can refund you in seconds, and most do.",
      "If they do not help and you paid by card, your bank can open a dispute. The shop then has to show what they sent, and the bank decides. That can take a few months.",
      { heading: "You do not recognise a payment" },
      {
        steps: [
          "Look at the shop's name in your [activity](/wallet?view=activity). It can differ from the sign over the door.",
          "If it was not you, sign out of all devices under [Account](/wallet?view=account) and remove your saved cards.",
          "[Write to us](/help/contact?topic=payment) with the date and amount. If a card was used, call your bank as well.",
        ],
      },
    ],
  },
  {
    slug: "rewards",
    audience: "customers",
    section: "Paying",
    title: "How rewards work",
    summary: "Stamps and cash back from shops you visit, however you pay.",
    also: "stamps loyalty points cashback free coffee expire",
    body: [
      "Some shops thank their regulars: every so many visits is on them, or you get a part of what you pay back to spend there. It counts whether you pay from your balance, by card or with a gift card.",
      "Your rewards are in your wallet, and the checkout offers them to you when you can use one. Each belongs to the shop that gave it.",
      "Paid by card without an account? Leave your email address on the page that says Paid. What you earned waits 30 days for you to sign in with it.",
      "The shop decides how long they last after your last visit. If an order is refunded, what it earned is taken back, and a reward you used on it is returned.",
    ],
  },
  {
    slug: "gift-cards",
    audience: "customers",
    section: "Paying",
    title: "Give or use a gift card",
    summary: "Money for one shop, to spend all at once or bit by bit.",
    also: "present voucher code birthday balance redeem claim lost",
    body: [
      "A shop that sells gift cards has a page for it, usually behind a code at the counter. Choose an amount, write a few words and pay. You need no account, and it can go by email or from you.",
      { heading: "You were given one" },
      {
        list: [
          "Save it to your wallet. From then on only you can spend it, and it is used first when you pay at that shop.",
          "Or use it without an account: when you pay, choose Add a code or gift card and type the code. What you do not spend stays on it.",
        ],
      },
      "It never runs out, and it works only at the shop that sold it. Until somebody saves it, whoever has the link can spend it, so treat the link like cash.",
      "If something you paid for with it is refunded, the money goes back on the card. To give back a card nobody has used, ask the shop.",
    ],
  },
  {
    slug: "planned-payments",
    audience: "customers",
    section: "Your money",
    title: "Send money on a date you choose",
    summary: "Rent on the 1st, an allowance every Friday, or once on a birthday.",
    also: "schedule standing order recurring repeat automatic monthly later",
    body: [
      {
        steps: [
          "Choose Send in your wallet, and type who and how much.",
          "Under When, pick a date, and whether it repeats every week, every two weeks or every month.",
          "Read the sentence that says what will happen, and confirm.",
        ],
      },
      "It goes at nine in the morning where you live. You can skip one, pause it or stop it under [Planned](/wallet?view=planned).",
      { heading: "When there is not enough in your balance" },
      "We try again every hour for a day, so money that arrives at noon is in time. After that the date is missed and we tell you. It is not sent late. Three missed in a row pause the plan.",
    ],
  },
  {
    slug: "savings-pots",
    audience: "customers",
    section: "Your money",
    title: "Put money aside in pots",
    summary: "For a trip, a gift or a rainy day, by hand or with the change from what you buy.",
    also: "save savings goal round up change interest target",
    body: [
      "Choose [Pots](/wallet?view=pots) in your wallet, give one a name and put something in. Checkout does not touch it, and you can take it back any time.",
      "Turn on round-ups and the change goes in by itself: pay $4.60, and $0.40 goes to the pot you chose.",
      "Pots pay no interest. The names you give them are yours alone.",
    ],
  },
  {
    slug: "statements",
    audience: "customers",
    section: "Your money",
    title: "Find a payment or get a statement",
    summary: "Search everything you ever did, or download a month as a PDF.",
    also: "history activity search pdf export spending budget month",
    body: [
      "Type a shop, a person or an amount in the search under [Activity](/wallet?view=activity). It looks through your whole history.",
      "[Statements](/wallet?view=statements) has a page for every month, with what you had before and after each line. You can print it or keep the file.",
      "[Spending](/wallet?view=spending) adds up what you paid shops each month. Set a budget there and we tell you when most of it is used. A budget never stops a payment.",
    ],
  },
  {
    slug: "stop-a-subscription",
    audience: "customers",
    section: "Paying",
    title: "Pause or end a subscription",
    summary: "In one step, any time, without asking the shop.",
    also: "cancel membership pass recurring renew unsubscribe charged again",
    body: [
      {
        steps: ["Open your [wallet](/wallet) and choose the subscription.", "Pause it or end it.", "You keep it until the time you paid for is over. Nothing is charged after that."],
      },
      "You can change how you pay there too, and keep a card as a backup for when your balance is short.",
      "When a payment does not go through, we tell you and try again. If it still fails, the subscription ends by itself and you owe nothing.",
      "To get back money you already paid, ask the shop. Any [refund](/help/refunds) arrives the way you paid.",
    ],
  },
  {
    slug: "switch-plans",
    audience: "customers",
    section: "Paying",
    title: "Switch to another plan",
    summary: "Move up or down. What you have not used comes off the price.",
    also: "upgrade downgrade change plan subscription bigger smaller credit difference",
    body: [
      {
        steps: [
          "Open your [wallet](/wallet), choose the subscription and press Switch plan. You see it when the shop has other plans for its members.",
          "Choose the plan, and whether it begins today or when your paid time is over.",
          "Check the amount and confirm.",
        ],
      },
      "If it begins today, you pay the new price less what you have not used. Halfway through a $30 month, $15 comes off, and a new month begins. If your plan is a number of things to collect, we count what is left of those too.",
      "If it begins later, you pay nothing today and keep what you have until then. You can change your mind until that day.",
      { note: "When what you have left is worth more than the new plan, it can only begin later. That way you never lose money you paid." },
    ],
  },
  {
    slug: "use-a-pass",
    audience: "customers",
    section: "Paying",
    title: "Use a pass at the counter",
    summary: "How to get what your subscription includes, such as a coffee a day.",
    also: "coffee pass redeem today number till daily free drink left",
    body: [
      {
        steps: [
          "At the counter, open your [wallet](/wallet) and choose the subscription.",
          "Press Use. Your phone shows a running clock and a four-digit number.",
          "The shop sees the same number and hands it over.",
        ],
      },
      { note: "Press it only when you are at the counter, because it counts as used straight away. If you pressed by mistake, ask the shop to give it back." },
      "A daily one comes back at midnight on the shop's clock. What you do not use does not add up. When a payment is late, the pass works again once it is paid.",
    ],
  },
  {
    slug: "what-shops-see",
    audience: "customers",
    section: "Paying",
    title: "What a shop knows about you",
    summary: "Your visits, but not your name, until you say yes.",
    also: "privacy share marketing email messages unsubscribe stop consent",
    body: [
      "A shop sees how often you came and what you spent there, under a short code. It sees nothing about other shops, and never your balance or your card number.",
      "After you pay, we ask once whether that shop may know your first name and email address and write to you. Both answers are fine, and we do not ask again.",
      "Joining a shop's subscription shows it your email address, so it can reach you about it.",
      "Changed your mind? Every message from a shop has a link that stops them at once, and your [account](/wallet?view=account) lists every shop you said yes to.",
    ],
  },
  // ---- shops ----
  {
    slug: "take-first-payment",
    audience: "shops",
    section: "Getting paid",
    title: "Take your first payment",
    summary: "A link, a printed code or the till. No website needed.",
    also: "start setup payment link qr code poster",
    body: [
      {
        steps: [
          "[Open your shop](/sign-up) with your email address.",
          "Choose [Payment links](/dashboard/links), give it a name and a price, or let the customer choose the amount.",
          "Send the link, or print its code and put it on the counter.",
        ],
      },
      "Customers can pay by card without an account. To take payments in person, open the [till](/till), add up the sale and let the customer scan the code on your screen. It says Paid within about a second.",
      "New shops start in test mode, where everything works and no real money moves. For a website or your own app, see the [docs](/docs).",
    ],
  },
  {
    slug: "fees",
    audience: "shops",
    section: "Getting paid",
    title: "What jwallet costs",
    summary: "What we take from each sale, and why your payout is less than your sales.",
    also: "price fee percent plan charge commission",
    body: [
      "We take a fee from each sale, lower when the customer pays from their jwallet balance than by card. The rates for every plan are on the [pricing page](/pricing). There are no monthly fees on the free plan.",
      "Your balance shows sales with our fee already taken off. Open any [payout](/dashboard/payouts) to see each sale, fee and refund that adds up to it.",
      "When you refund a sale, our fee on it is not returned.",
    ],
  },
  {
    slug: "payouts",
    audience: "shops",
    section: "Getting paid",
    title: "When money reaches your bank",
    summary: "The usual two working days, or minutes when you cannot wait.",
    also: "payout transfer bank schedule instant late missing",
    body: [
      "Sales clear first, then go to your bank by themselves on the days you chose. They usually arrive about two working days later. Regular payouts are free.",
      `Need it now? An instant payout usually lands within 30 minutes, nights and weekends included. It costs ${INSTANT_PAYOUT.fee_bps / 100}%, at least ${cents(INSTANT_PAYOUT.fee_minimum)}, and you see the fee before you confirm. You can use it once one regular payout has arrived.`,
      { heading: "A payout has not arrived" },
      {
        list: [
          "Weekends and bank holidays do not count as working days.",
          "If you changed your bank account, payouts pause for 24 hours. That protects you if it was not you.",
          "If your bank sent it back, we email you, and the money returns to your balance for the next payout.",
        ],
      },
      "See whether [payouts are late for everyone](/status), or [write to us](/help/contact?topic=shop) with the payout's date.",
    ],
  },
  {
    slug: "give-a-refund",
    audience: "shops",
    section: "After the sale",
    title: "Refund a customer",
    summary: "All of it or part of it, in two clicks.",
    also: "refund return partial cancel",
    body: [
      {
        steps: [
          "Open the order from [Orders](/dashboard).",
          "Choose Refund, and type a smaller amount if it is only part of it.",
          "Confirm. The customer gets an email.",
        ],
      },
      "It comes out of your balance and goes back the way they paid: at once to a jwallet balance, within five to ten days to a card. A refund cannot be undone.",
      "Refund before the customer goes to their bank. A dispute takes longer and may cost you the bank's fee as well.",
    ],
  },
  {
    slug: "disputes",
    audience: "shops",
    section: "After the sale",
    title: "A customer disputed a payment",
    summary: "You have until the date shown to answer. What to send.",
    also: "chargeback evidence bank fraud won lost",
    body: [
      "A dispute means the customer asked their bank for the money back. We email you, and set the amount aside until the bank decides.",
      {
        steps: [
          "Open it under [Disputes](/dashboard/disputes) and read the reason.",
          "If they are right, accept it. That ends it.",
          "If not, answer before the date shown, with proof that fits the reason: a delivery confirmation, a receipt they signed, what you wrote to each other, your refund policy.",
        ],
      },
      { note: "You can answer once, and not after the date. The bank decides, not us, and it can take up to three months." },
      "If you win, the money goes back to your balance. If the bank charged a fee, we pass it on and add nothing.",
    ],
  },
  {
    slug: "team",
    audience: "shops",
    section: "Your shop",
    title: "Let your team in",
    summary: "Give each person their own sign-in, with only what they need.",
    also: "staff employee cashier role permission invite remove",
    body: [
      "Choose [Team](/dashboard/team) and invite people by email. They sign in with their own address, so nobody shares a password.",
      {
        list: [
          "Cashier: takes payments at the till and sees nothing else.",
          "Viewer: sees everything, changes nothing.",
          "Support: looks up orders, gives refunds and answers disputes.",
          "Developer: the same, and manages API keys and webhooks.",
          "Admin: all of it, except choosing owners.",
          "Owner: everything.",
        ],
      },
      "When someone leaves, remove them there. They are signed out at once.",
    ],
  },
  {
    slug: "money-on-hold",
    audience: "shops",
    section: "Your shop",
    title: "Why some of my balance is on hold",
    summary: "What pending, held and reserved mean.",
    also: "reserve hold pending restricted stopped paused",
    body: [
      {
        list: [
          "Pending: recent sales that have not cleared yet. They become available by themselves.",
          "Held: set aside for something open, such as a dispute.",
          "Reserved: a part we keep for a while to cover refunds, given back on a date you can see.",
          "Rewards: what your regulars have earned and not used yet. It is your money until they spend it with you.",
        ],
      },
      "If payments or payouts are stopped, your dashboard says so. [Write to us](/help/contact?topic=shop) and a person will tell you what we need.",
    ],
  },
  {
    slug: "sell-subscriptions",
    audience: "shops",
    section: "Getting paid",
    title: "Sell a subscription",
    summary: "People join once and pay by themselves after that.",
    also: "membership pass recurring plan monthly weekly coffee",
    body: [
      {
        steps: [
          "Choose [Subscriptions](/dashboard/subscriptions) and make a plan: a name, a price and how often it is paid. Add free days if you like.",
          "Send its link, or print the code and put it on the counter.",
          "Customers join on their phone. You see who has joined, who is late and who left.",
        ],
      },
      "A plan can include something to collect, such as one coffee a day. Members press a button on their phone, and your till shows a matching number under [Passes](/till/passes). Press Give back there if it was a mistake.",
      { note: "The price and the period cannot change later, because people agreed to them. Make a new plan instead, and close the old one to new people." },
      "Members can [switch](/help/switch-plans) between your plans by themselves. What they have not used comes off the new price, and you are paid the difference like any other sale. To keep a plan out of that list, untick it under Edit.",
      "When a payment fails we try again and tell the customer. If it keeps failing, the subscription ends. You cannot charge someone by hand, and they can leave whenever they want.",
    ],
  },
  {
    slug: "sell-gift-cards",
    audience: "shops",
    section: "Getting paid",
    title: "Sell gift cards",
    summary: "A page that sells them, and money that reaches you as they are spent.",
    also: "voucher present prepaid balance liability",
    body: [
      "Switch them on under [Gift cards](/dashboard/gift-cards). You get a link and a poster to show at the counter. People choose any amount from $5 to $500.",
      "They work at your checkout, on payment links and at the till. The customer types the code, or has the card in their wallet. A discount code comes off first, then the gift card, then a reward.",
      { heading: "The money" },
      {
        list: [
          "You pay the usual fee once, when the card is sold. Spending it costs nothing more.",
          "Until it is spent it belongs to whoever holds the card, so it is kept apart and joins your balance as they spend it.",
          "Sales tax is due when it is spent, not when it is sold.",
          "You can refund what has not been spent, from the payment that bought the card.",
        ],
      },
      "You see the last four letters of a card, never the whole code. If you stop selling, cards you sold go on working.",
    ],
  },
  {
    slug: "send-an-invoice",
    audience: "shops",
    section: "Getting paid",
    title: "Send an invoice or a quote",
    summary: "Write it, send it, and get paid online. Reminders go out by themselves.",
    also: "bill deposit due overdue reminder pdf estimate",
    body: [
      {
        steps: [
          "Choose [Invoices](/dashboard/invoices) and write a new one. You see the page your customer will get beside it.",
          "Send it. It gets the next number, and its content cannot change after that.",
          "Your customer pays from the email. They need no account to pay by card.",
        ],
      },
      "We remind them three days before it is due, on the day, and three, seven and fourteen days after. Reminders stop when it is paid.",
      "A quote becomes an invoice when the customer accepts it. If they pay you in cash or by bank, record that on the invoice.",
    ],
  },
  {
    slug: "know-your-customers",
    audience: "shops",
    section: "Your shop",
    title: "See who comes back, and write to them",
    summary: "Visits for everyone, names for those who said yes.",
    also: "crm marketing campaign loyalty regulars email list lapsed",
    body: [
      "[Customers](/dashboard/customers) shows everyone who paid you signed in: how often they come, what they spend and when you last saw them. People who pay by card without an account are not in it.",
      "Names and email addresses appear when a customer shares them. We ask them once, after they pay.",
      "You can write to those who said yes, to one person or to a group such as people who stopped coming. Each customer gets at most one message from you in seven days, and can stop them with one tap.",
    ],
  },
  {
    slug: "tax-and-books",
    audience: "shops",
    section: "Your shop",
    title: "Sales tax and your bookkeeping",
    summary: "What to give the tax office, and files for Xero and QuickBooks.",
    also: "vat gst accountant accounting report export csv statement xero quickbooks",
    body: [
      "Set your rates once under [Settings](/dashboard/settings). We work the tax out on every sale and show it on the receipt.",
      {
        list: [
          "[Tax](/dashboard/reports/tax): what you collected for each rate, less what you refunded.",
          "[Statement](/dashboard/reports/statement): what came in, what went out and what was left, month by month.",
          "[Accounting](/dashboard/reports/accounting): your month as entries that Xero and QuickBooks can read.",
        ],
      },
      { note: "We add the figures up. Which rate applies to what you sell, and when to file, is a question for your accountant." },
    ],
  },
];

export const AUDIENCES: Record<Audience, string> = { customers: "For customers", shops: "For shops" };

export const article = (slug: string) => ARTICLES.find((one) => one.slug === slug);

// [["Signing in", [...]], ...] in the order they are written.
export function sections(audience: Audience): [string, Article[]][] {
  const found = new Map<string, Article[]>();
  for (const one of ARTICLES) if (one.audience === audience) found.set(one.section, [...(found.get(one.section) ?? []), one]);
  return [...found];
}

const lines = (block: Block): string[] =>
  typeof block === "string" ? [block] : "steps" in block ? block.steps : "list" in block ? block.list : "note" in block ? [block.note] : [block.heading];

export const plain = (text: string) => text.replace(/\[([^\]]+)\]\([^)]+\)/g, "$1");
export const textOf = (one: Article) => plain(one.body.flatMap(lines).join(" "));
export const linksIn = (one: Article) => [...one.body.flatMap(lines).join(" ").matchAll(/\]\(([^)]+)\)/g)].map((match) => match[1]);
