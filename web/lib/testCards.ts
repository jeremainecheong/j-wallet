// Stripe's published test card numbers and the ready-made PaymentMethod each one
// stands for. The card form looks a number up here, so digits never leave the browser.
type TestCard = { number: string; brand: string; id: string; label?: string };

export const TEST_CARDS: TestCard[] = [
  { number: "4242424242424242", brand: "visa", id: "pm_card_visa", label: "Pays" },
  { number: "5555555555554444", brand: "mastercard", id: "pm_card_mastercard", label: "Pays" },
  { number: "4000000000003220", brand: "visa", id: "pm_card_threeDSecure2Required", label: "Asks the bank first" },
  { number: "4000000000009995", brand: "visa", id: "pm_card_chargeDeclinedInsufficientFunds", label: "Not enough funds" },
  { number: "4000000000000002", brand: "visa", id: "pm_card_chargeDeclined", label: "Declined" },
  { number: "4000000000000259", brand: "visa", id: "pm_card_createDispute", label: "Pays, then is disputed" },
  { number: "4000000000005126", brand: "visa", id: "pm_card_refundFail", label: "Pays, but refunds bounce" },
  { number: "4000056655665556", brand: "visa", id: "pm_card_visa_debit" },
  { number: "371449635398431", brand: "amex", id: "pm_card_amex" },
  { number: "378282246310005", brand: "amex", id: "pm_card_amex" },
  { number: "4000000000000077", brand: "visa", id: "pm_card_bypassPending" },
  { number: "4100000000000019", brand: "visa", id: "pm_card_chargeDeclinedFraudulent" },
  { number: "4000000000000069", brand: "visa", id: "pm_card_chargeDeclinedExpiredCard" },
  { number: "4000000000000127", brand: "visa", id: "pm_card_chargeDeclinedIncorrectCvc" },
];

const digits = (value: string) => value.replace(/\D/g, "");

export function cardBrand(number: string): string | null {
  const n = digits(number);
  if (/^4/.test(n)) return "visa";
  if (/^(5[1-5]|2[2-7])/.test(n)) return "mastercard";
  if (/^3[47]/.test(n)) return "amex";
  if (/^(6011|65|64[4-9])/.test(n)) return "discover";
  return null;
}

// Groups of four, or 4-6-5 for American Express.
export function formatCardNumber(value: string): string {
  const amex = cardBrand(value) === "amex";
  const n = digits(value).slice(0, amex ? 15 : 16);
  const groups = amex ? [n.slice(0, 4), n.slice(4, 10), n.slice(10)] : (n.match(/.{1,4}/g) ?? []);
  return groups.filter(Boolean).join(" ");
}

// "1230" and "12/30" read as 12 / 30; a first digit above 1 can only be a single-digit month.
export function formatExpiry(value: string): string {
  let n = digits(value).slice(0, 4);
  if (/^[2-9]/.test(n)) n = `0${n}`.slice(0, 4);
  return n.length > 2 ? `${n.slice(0, 2)} / ${n.slice(2)}` : n;
}

export type CardFields = { number: string; expiry: string; cvc: string };
export type CardProblem = { field: keyof CardFields; message: string };

// The PaymentMethod for what was typed, or the first thing to correct.
export function testPaymentMethod(card: CardFields, today = new Date()): { id: string } | CardProblem {
  const number = digits(card.number);
  const amex = cardBrand(number) === "amex";
  if (number.length < (amex ? 15 : 16)) return { field: "number", message: "Enter the full card number." };
  const match = TEST_CARDS.find((c) => c.number === number);
  if (!match) {
    return { field: "number", message: "Real cards are not accepted here. Use a test card, such as 4242 4242 4242 4242." };
  }
  const expiry = digits(card.expiry);
  const month = Number(expiry.slice(0, 2));
  if (expiry.length !== 4 || month < 1 || month > 12) return { field: "expiry", message: "Enter the expiry date as MM / YY." };
  // A card is good until the end of its month.
  if (new Date(2000 + Number(expiry.slice(2)), month, 1) <= today) return { field: "expiry", message: "This card has expired." };
  if (digits(card.cvc).length !== (amex ? 4 : 3)) {
    return { field: "cvc", message: `Enter the ${amex ? 4 : 3}-digit security code.` };
  }
  return { id: match.id };
}
