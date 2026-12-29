import { Card, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { restMoney } from "@/lib/merchant/format";
import type { TaxLine } from "@/lib/reports/types";
import { percent } from "@/lib/tax";

export function TaxTable({ taxes, currency }: { taxes: TaxLine[]; currency: string }) {
  const money = (amount: number) => restMoney(amount, currency);
  return (
    <Card className="min-w-0 gap-4 pb-2">
      <CardHeader>
        <CardTitle>By rate</CardTitle>
      </CardHeader>
      <Table>
        <TableHeader>
          <TableRow>
            <TableHead className="pl-6">Rate</TableHead>
            <TableHead className="text-right max-md:hidden">Sales before tax</TableHead>
            <TableHead className="text-right max-md:hidden">Refunds before tax</TableHead>
            <TableHead className="text-right max-md:hidden">Tax on sales</TableHead>
            <TableHead className="text-right max-md:hidden">Tax refunded</TableHead>
            <TableHead className="pr-6 text-right">Tax to pay</TableHead>
          </TableRow>
        </TableHeader>
        <TableBody>
          {taxes.map((tax) => (
            <TableRow key={`${tax.name}${tax.percent_ppm}`}>
              <TableCell className="py-3.5 pl-6 whitespace-normal">
                <span className="font-medium break-words">{tax.name || "Without tax"}</span> {tax.name && <span className="tabular text-muted-foreground">{percent(tax.percent_ppm)}</span>}
                <span className="text-muted-foreground tabular block text-xs md:hidden">on {money(tax.sales - tax.tax - tax.refunds + tax.tax_refunded)}</span>
              </TableCell>
              <TableCell className="tabular text-right max-md:hidden">{money(tax.sales - tax.tax)}</TableCell>
              <TableCell className="tabular text-muted-foreground text-right max-md:hidden">{money(tax.tax_refunded - tax.refunds)}</TableCell>
              <TableCell className="tabular text-right max-md:hidden">{money(tax.tax)}</TableCell>
              <TableCell className="tabular text-muted-foreground text-right max-md:hidden">{money(-tax.tax_refunded)}</TableCell>
              <TableCell className="tabular pr-6 text-right font-semibold">{money(tax.tax - tax.tax_refunded)}</TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
    </Card>
  );
}
