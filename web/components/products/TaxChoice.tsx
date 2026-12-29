import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { percent, UNTAXED, type TaxSettings } from "@/lib/tax";

const USUAL = "usual";

// An item keeps to the shop's usual rate unless it is told otherwise. A rate the shop stopped using counts as the usual one.
export function TaxChoice({ chosen, tax }: { chosen?: string | null; tax: TaxSettings }) {
  const usual = tax.rates.find((rate) => rate.id === tax.default_rate);
  const known = chosen === UNTAXED || tax.rates.some((rate) => rate.id === chosen);
  return (
    <div className="grid gap-2">
      <Label htmlFor="item-tax">Sales tax</Label>
      <Select name="taxRate" defaultValue={known ? chosen! : USUAL}>
        <SelectTrigger id="item-tax" className="h-11 w-full">
          <SelectValue />
        </SelectTrigger>
        <SelectContent>
          <SelectItem value={USUAL}>{usual ? `Your usual rate, ${usual.name} ${percent(usual.percent_ppm)}` : "Your usual rate, no tax"}</SelectItem>
          {tax.rates
            .filter((rate) => rate !== usual)
            .map((rate) => (
              <SelectItem key={rate.id} value={rate.id}>
                {rate.name} {percent(rate.percent_ppm)}
              </SelectItem>
            ))}
          <SelectItem value={UNTAXED}>No tax</SelectItem>
        </SelectContent>
      </Select>
    </div>
  );
}
