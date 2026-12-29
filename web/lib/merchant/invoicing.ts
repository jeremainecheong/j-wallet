import "server-only";
import { cache } from "react";
import type { TaxChoice } from "@/components/invoices/InvoiceEditor";
import type { InvoiceDocument } from "@/lib/invoices/document";
import { ApiError } from "@/lib/edge";
import { percent, rateFor, UNTAXED, type TaxSettings } from "@/lib/tax";
import { currentTeam, teamApi } from "@/lib/team/api";
import { merchantApi } from "./api";
import { tillApi } from "@/lib/till/api";
import type { Till } from "@/lib/till/types";
import type { Offered } from "./invoiceDraft";
import type { InvoiceSettings } from "./invoices";

export const invoiceSettings = cache(() => merchantApi<InvoiceSettings>("/invoicing/settings"));

// Who the invoice is from, the taxes to choose from, and the date where the shop is.
export const invoicingShop = cache(async (): Promise<{ shop: InvoiceDocument["shop"]; taxes: TaxChoice[]; today: string }> => {
  const team = await currentTeam();
  const [settings, tax] = await Promise.all([
    invoiceSettings(),
    teamApi<TaxSettings>(`/app/organisations/${team.organisation.id}/tax?merchant_id=${team.merchantId}`),
  ]);
  return { shop: { name: team.organisation.name, address: settings.address || null, taxNumber: tax.number || null }, taxes: taxChoices(tax), today: settings.today };
});

// Only a help while typing, so an invoice can be written without it.
export async function offered(): Promise<Offered[]> {
  try {
    const { items } = await tillApi<Till>("", (await currentTeam()).merchantId);
    const names = new Map(items.map(({ name, price, tax_rate }) => [name, { name, price, tax_rate }]));
    return [...names.values()];
  } catch (error) {
    if (error instanceof ApiError) return [];
    throw error;
  }
}

// Nothing chosen is the shop's usual rate. A shop without rates has nothing to choose.
function taxChoices(tax: TaxSettings): TaxChoice[] {
  if (tax.rates.length === 0) return [];
  const usual = rateFor(tax, null);
  const choice = ({ id, name, percent_ppm }: TaxSettings["rates"][number]) => ({ id, label: `${name} ${percent(percent_ppm)}` });
  const others = tax.rates.filter((rate) => rate.id !== usual?.id).map(choice);
  return usual ? [{ ...choice(usual), id: "" }, ...others, { id: UNTAXED, label: "No tax" }] : [{ id: "", label: "No tax" }, ...others];
}
