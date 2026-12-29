// The tips a customer is offered, in minor units.
const SMALL_SALE = 1000;
const LEAST_CAP = 2000;

// A percentage of a coffee is an odd number of cents, so small sales get round amounts.
export function tipChoices(subtotal: number): { label: string | null; tip: number }[] {
  if (subtotal < SMALL_SALE) return [100, 200, 300].map((tip) => ({ label: null, tip }));
  return [10, 15, 20].map((percent) => ({ label: `${percent}%`, tip: Math.round((subtotal * percent) / 100) }));
}

// The most that is taken for a tip, so a slip of the finger cannot cost a fortune. The same rule as Till::Sales in core.
export const mostTip = (subtotal: number) => Math.max(subtotal, LEAST_CAP);
