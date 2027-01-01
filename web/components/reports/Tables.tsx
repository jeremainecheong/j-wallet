"use client";

import { useState } from "react";
import { Receipt } from "@/components/icons";
import { Photo } from "@/components/products/Photo";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { restMoney } from "@/lib/merchant/format";
import type { Keyed, SalesReport } from "@/lib/reports/types";
import { bucketText, ordersText } from "@/lib/reports/view";

const FIRST = 10;

// photos: the picture of each product that has one.
export function ItemsCard({ report, photos = {} }: { report: SalesReport; photos?: Record<string, string> }) {
  const [all, setAll] = useState(false);
  const { items, item_count: count, currency } = report;
  const shown = all ? items : items.slice(0, FIRST);
  const top = items[0]?.amount || 1;
  const pictured = items.some((item) => item.product && photos[item.product]);
  return (
    <Card className="min-w-0 gap-4">
      <CardHeader>
        <CardTitle>What sold</CardTitle>
        <CardDescription>{count > items.length ? `The ${items.length} that brought in the most, of ${count.toLocaleString("en-US")}. Refunds are not taken off.` : "Refunds are not taken off."}</CardDescription>
      </CardHeader>
      <Table>
        <TableHeader>
          <TableRow>
            <TableHead>Item</TableHead>
            <TableHead className="big-text:hidden text-right">Sold</TableHead>
            <TableHead className="text-right">Sales</TableHead>
          </TableRow>
        </TableHeader>
        <TableBody>
          {shown.map((item) => (
            <TableRow key={`${item.product}${item.name}${item.detail}`}>
              <TableCell className="w-full max-w-0 py-3">
                <span className="flex items-center gap-4">
                  {pictured &&
                    (item.product && photos[item.product] ? (
                      <Photo id={photos[item.product]} className="bg-shelf size-11 shrink-0 rounded-xl" />
                    ) : (
                      <span aria-hidden className="bg-accent text-accent-foreground/60 grid size-11 shrink-0 place-items-center rounded-xl">
                        <Receipt className="size-5" />
                      </span>
                    ))}
                  <span className="min-w-0 flex-1">
                    <span className="big-text:whitespace-normal block font-medium sm:truncate">{item.name || "Sales without a named item"}</span>
                    {item.detail && <span className="text-muted-foreground big-text:whitespace-normal block text-xs sm:truncate">{item.detail}</span>}
                    <span className="bg-primary/8 mt-2 block h-1 rounded-full" aria-hidden>
                      <span className="bg-primary block h-full rounded-full" style={{ width: `${(item.amount / top) * 100}%`, minWidth: 3 }} />
                    </span>
                  </span>
                </span>
              </TableCell>
              <TableCell className="big-text:hidden tabular text-muted-foreground text-right">{item.quantity.toLocaleString("en-US")}</TableCell>
              <TableCell className="tabular text-right font-medium">{restMoney(item.amount, currency)}</TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
      <More count={items.length} all={all} onToggle={() => setAll(!all)} />
    </Card>
  );
}

const TITLES = { hour: "Hour by hour", day: "Day by day", week: "Week by week", month: "Month by month" };

// The chart's figures as text, the latest first.
export function TimesCard({ report, times }: { report: SalesReport; times: Keyed[] }) {
  const [all, setAll] = useState(false);
  const { bucket, currency } = report;
  // A shop that opened in the middle of these days did not sell nothing before.
  const opened = times.findIndex((time) => time.orders !== 0 || time.kept !== 0);
  const rows = times.slice(Math.max(0, opened)).reverse();
  const money = (amount: number) => restMoney(amount, currency);
  const less = (amount: number) => (amount === 0 ? "" : money(-amount));
  return (
    <Card className="min-w-0 gap-4 pb-2">
      <CardHeader>
        <CardTitle>{TITLES[bucket]}</CardTitle>
      </CardHeader>
      <Table>
        <TableHeader>
          <TableRow>
            <TableHead>{bucket}</TableHead>
            <TableHead className="text-right max-md:hidden">Orders</TableHead>
            <TableHead className="big-text:hidden text-right">Sales</TableHead>
            <TableHead className="text-right max-md:hidden">Refunds</TableHead>
            <TableHead className="text-right max-md:hidden">Fees</TableHead>
            <TableHead className="text-right">You keep</TableHead>
          </TableRow>
        </TableHeader>
        <TableBody>
          {(all ? rows : rows.slice(0, FIRST)).map((row) => (
            <TableRow key={row.key}>
              <TableCell className="big-text:whitespace-normal py-3">
                <span className="block font-medium first-letter:capitalize">{bucketText(bucket, row.key, true)}</span>
                <span className="text-muted-foreground block text-xs md:hidden">{ordersText(row.orders)}</span>
              </TableCell>
              <TableCell className="tabular text-right max-md:hidden">{row.orders.toLocaleString("en-US")}</TableCell>
              <TableCell className="big-text:hidden tabular text-right">{money(row.sales)}</TableCell>
              <TableCell className="tabular text-muted-foreground text-right max-md:hidden">{less(row.refunds)}</TableCell>
              <TableCell className="tabular text-muted-foreground text-right max-md:hidden">{less(row.fees)}</TableCell>
              <TableCell className="tabular text-right font-semibold">{money(row.kept)}</TableCell>
            </TableRow>
          ))}
        </TableBody>
      </Table>
      <More count={rows.length} all={all} onToggle={() => setAll(!all)} />
    </Card>
  );
}

function More({ count, all, onToggle }: { count: number; all: boolean; onToggle: () => void }) {
  if (count <= FIRST) return null;
  return (
    <CardContent>
      <Button variant="outline" size="sm" onClick={onToggle}>
        {all ? "Show fewer" : `Show all ${count}`}
      </Button>
    </CardContent>
  );
}
