// How the till watches a sale: often enough that Paid shows within a second, and never two questions at once.
import type { Sale, SaleStatus } from "./types";

const WAITING_MS = 900;
const CUSTOMER_THERE_MS = 350;
const OFFLINE_MS = 1500;

export const settled = (status: SaleStatus) => status === "paid" || status === "cancelled" || status === "expired";

export type Follow = {
  read: () => Promise<Sale>;
  onSale: (sale: Sale) => void;
  // Whether the last question was answered.
  onReach: (reached: boolean) => void;
};

// Starts watching at once and returns { stop, now }; now() asks again without waiting its turn.
export function follow({ read, onSale, onReach }: Follow) {
  let stopped = false;
  let asking = false;
  // A payment that beat the clock by a moment can still be on its way when the sale runs out, so look once more.
  let lastLook = false;
  let timer: ReturnType<typeof setTimeout> | undefined;

  const ask = async () => {
    clearTimeout(timer);
    if (stopped || asking) return;
    asking = true;
    let wait = OFFLINE_MS;
    try {
      const sale = await read();
      if (stopped) return;
      onReach(true);
      onSale(sale);
      if (settled(sale.status)) {
        if (sale.status !== "expired" || lastLook) return;
        lastLook = true;
        wait = 3000;
      } else {
        wait = sale.status === "waiting" ? WAITING_MS : CUSTOMER_THERE_MS;
      }
    } catch {
      if (stopped) return;
      onReach(false);
    } finally {
      asking = false;
    }
    timer = setTimeout(ask, wait);
  };
  void ask();
  return {
    now: () => void ask(),
    stop: () => {
      stopped = true;
      clearTimeout(timer);
    },
  };
}
