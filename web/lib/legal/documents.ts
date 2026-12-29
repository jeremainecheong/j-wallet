// The terms, the privacy notice and the security page. All three are drafts
// that no lawyer has read, and each page says so. State only what the app
// does; when that changes, change it here and move the date.
import type { Block } from "@/lib/help/articles";

export type LegalDocument = { title: string; summary: string; updated: string; body: Block[]; afterRetention?: Block[] };

const UPDATED = "29 December 2026";

export const TERMS: LegalDocument = {
  title: "Terms of use",
  summary: "What you can expect from jwallet, and what we expect from you.",
  updated: UPDATED,
  body: [
    { heading: "What jwallet is" },
    "jwallet lets people keep a balance and pay with it, and lets shops take payments. This version is a demo: the shops are invented, the money is not real, and nothing here is an offer of a financial service.",
    { heading: "Your account" },
    {
      list: [
        "One person, one account. Use an email address that is yours, because whoever reads it can sign in.",
        "Never pass on a sign-in code. We do not ask for it.",
        "Tell us at once if someone else gets in. You can [sign out of every device](/wallet?view=account) yourself.",
      ],
    },
    { heading: "Your balance" },
    {
      list: [
        "You can spend it in shops and send it to other people, within the [limits of your account level](/help/limits).",
        "A payment to a shop is final once the shop has it. The shop decides on refunds, and you can [question a card payment with your bank](/help/problem-with-a-purchase).",
        "Money from a bank top-up can come back to the bank. If you have spent it by then, you owe it to us.",
        "The balance earns no interest. A real service would have to say here who holds the money and how it is protected.",
      ],
    },
    { heading: "If you run a shop" },
    {
      list: [
        "You sell real things lawfully, describe them truthfully and deliver them.",
        "You pay the [fees of your plan](/pricing). We take them from each payment before paying you out.",
        "Refunds and lost disputes come out of your balance. We may hold back part of it when we expect more of them.",
        "What customers share with you is for your shop alone. Write to them only when they agreed to it.",
      ],
    },
    { heading: "What is not allowed" },
    "Do not use jwallet for anything unlawful, to hide where money comes from, to pay yourself with your own cards, or to get into what belongs to others.",
    { heading: "When we stop an account" },
    "We may stop an account, or a part of it, when the law tells us to or when we see signs of fraud. We tell you what is stopped, and you can [write to us](/help/contact) to have a person look again.",
    { heading: "Leaving" },
    "You can [delete your account](/wallet?view=account) at any time once your balance is empty and nothing is open. Shops keep the records of what they sold.",
    { heading: "When something goes wrong" },
    "We try to keep jwallet running at all times and say on the [status page](/status) when it is not. How far each side is liable to the other, and which country's law applies, is for a lawyer to write.",
  ],
};

export const PRIVACY: LegalDocument = {
  title: "Privacy",
  summary: "What we know about you, why, who else sees it, and when it goes.",
  updated: UPDATED,
  body: [
    { heading: "What we hold" },
    {
      list: [
        "Who you are: your email address, and your name and country once you give them.",
        "How you pay: the brand and last four digits of cards, the name and last four digits of bank accounts. Full numbers go straight to Stripe, our payment processor, and never reach us.",
        "What you do: payments, refunds, transfers, requests, rewards, subscriptions and savings pots, with the names and notes you give them.",
        "How you sign in: the codes we sent, and the public half of your passkeys. Your face and fingerprint never leave your device.",
        "What you order ahead: the name to call out, and your note to the shop.",
        "What you share with shops, and the messages they sent you.",
        "Where to reach your phone, if you turn on notifications.",
        "Which browsers you sign in from, and whether a payment looked like fraud. Browser and network address are kept as a code, not as they are.",
        "What you write to our support team.",
      ],
    },
    "We do not sell any of it, show adverts, or follow you on other sites.",
    { heading: "Who else sees it" },
    {
      list: [
        "The shop you pay sees what you bought, when and for how much. It learns your name and address only if you choose to share them.",
        "People you send money to, or ask for it, see your email address.",
        "Stripe handles cards, banks and identity checks, and keeps its own records of them.",
        "Our support staff can open your account to help you. Each time is written down, and your download shows when.",
        "Authorities, where the law obliges us.",
      ],
    },
    { heading: "What you can do" },
    {
      list: [
        "[Download everything](/wallet?view=account) we hold about you, whenever you like.",
        "[Correct your name and country](/wallet/verify) in your wallet.",
        "[Choose which emails you get](/wallet?view=account).",
        "[Delete your account](/wallet?view=account). It goes after two weeks, and you can change your mind until then.",
        "[Ask us anything](/help/contact?topic=privacy) about your data.",
      ],
    },
    { heading: "How long we keep it" },
    "Every day we remove what is older than this:",
  ],
  afterRetention: [
    { heading: "What stays" },
    "Payments, refunds and transfers stay, because accounts have to add up and the law asks for them for years. So does the log of what our staff did, which nobody can change. When you delete your account, the payments stay without your name, address or cards. We keep who the account belonged to locked away for five years, in case a court or an authority asks. Checks for fraud stay for two years, so that nobody can wipe their tracks by leaving. Invoices stay with the shop that wrote them. Only an administrator can look, and each look is recorded with its reason.",
    "If a shop refunds you after your account is gone, the money waits in it. [Write to us](/help/contact) and we will find it.",
    { heading: "Cookies" },
    "One keeps you signed in, and one remembers which shop is open in the dashboard. Neither is used to follow you. Light or dark is remembered on your device.",
    { heading: "Who is responsible" },
    "A real service names its company, its address and its data protection contact here, and says on which legal ground it uses each kind of data. This demo has no company behind it.",
  ],
};

export const SECURITY: LegalDocument = {
  title: "Security",
  summary: "How we look after your money and your data, and what we have not done yet.",
  updated: UPDATED,
  body: [
    { heading: "Your account" },
    {
      list: [
        "There are no passwords to steal. You sign in with a code from your inbox, or with your face, finger or screen lock.",
        "A code works once and for ten minutes, and guessing is cut off after a few tries.",
        "We email you when a card, a bank or a passkey is added or removed.",
        "Downloading your data and deleting your account each need a new code.",
      ],
    },
    { heading: "Your money" },
    {
      list: [
        "Every movement is written twice, once for where money left and once for where it arrived, and the two must match to the cent.",
        "A payment you repeat by accident, on a bad connection for example, is made once.",
        "Our books are compared with our payment processor's all day long, and a person looks at every difference.",
      ],
    },
    { heading: "Your data" },
    {
      list: [
        "Card numbers and identity documents go straight to Stripe. We never see them.",
        "Names, and what you write to support, are encrypted with keys kept apart from the data. Email addresses are not, because we look accounts up by them.",
        "Staff sign in with a password and a second factor, see only what their role allows, and leave a record of every customer they open.",
      ],
    },
    { heading: "What we have not done" },
    "No outside firm has tested or audited jwallet, and we hold no security certificate. We say so because a badge we did not earn would tell you nothing. A business must have both done before it handles real money.",
    { heading: "Found a weakness?" },
    "[Tell us](/help/contact) what you found and how to see it. Look only at your own accounts, do not disturb anyone else's, and give us time to repair it before you write about it.",
  ],
};
