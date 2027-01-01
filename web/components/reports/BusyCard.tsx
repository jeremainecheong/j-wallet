"use client";

import { useState } from "react";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { restMoney } from "@/lib/merchant/format";
import type { SalesReport } from "@/lib/reports/types";
import { heat, hourText, ordersText, WEEKDAYS } from "@/lib/reports/view";

const STEPS = 5;
// Sage, from the palest tint for an empty hour to the full colour for the busiest.
const tone = (step: number) => `color-mix(in oklab, var(--primary) ${step === 0 ? 7 : 10 + step * 18}%, var(--background))`;

// When the shop is busy: the hours down, the days across, darker for more orders.
export function BusyCard({ week, currency }: { week: SalesReport["week"]; currency: string }) {
  const [at, setAt] = useState<{ weekday: number; hour: number } | null>(null);
  const { hours, cells, most, busiest } = heat(week);
  const say = ({ weekday, hour }: { weekday: number; hour: number }) => {
    const cell = cells.get(`${weekday} ${hour}`);
    return `${WEEKDAYS[weekday - 1]}, ${hourText(hour)} to ${hourText(hour + 1)}: ${cell ? `${ordersText(cell.orders)}, ${restMoney(cell.sales, currency)}` : "no orders"}`;
  };
  const shade = (orders: number) => (orders === 0 ? 0 : Math.ceil((orders / most) * STEPS));

  return (
    <Card className="min-w-0">
      <CardHeader>
        <CardTitle>Busiest times</CardTitle>
        <CardDescription className="tabular min-h-5" aria-live="off">
          {at ? say(at) : busiest ? `${WEEKDAYS[busiest.weekday - 1]}s from ${hourText(busiest.hour)} to ${hourText(busiest.hour + 1)} bring the most orders.` : "The hours you sell in show up here."}
        </CardDescription>
      </CardHeader>
      {busiest && (
        <CardContent className="flex flex-1 flex-col gap-4">
          <table className="w-full flex-1 table-fixed border-separate border-spacing-[3px]" onPointerLeave={() => setAt(null)}>
            <thead>
              <tr className="text-muted-foreground text-xs">
                <th className="big-text:w-16 w-12">
                  <span className="sr-only">Hour</span>
                </th>
                {WEEKDAYS.map((day) => (
                  <th key={day} scope="col" className="pb-1 font-normal">
                    <span aria-hidden>
                      {day[0]}
                      <span className="big-text:hidden">{day.slice(1, 3)}</span>
                    </span>
                    <span className="sr-only">{day}</span>
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {hours.map((hour) => (
                <tr key={hour}>
                  <th scope="row" className="text-muted-foreground pr-2 text-right text-xs font-normal whitespace-nowrap">
                    {hourText(hour)}
                  </th>
                  {WEEKDAYS.map((day, i) => {
                    const weekday = i + 1;
                    const orders = cells.get(`${weekday} ${hour}`)?.orders ?? 0;
                    const active = at?.weekday === weekday && at.hour === hour;
                    return (
                      <td key={day} className="h-7 p-0" onPointerEnter={() => setAt({ weekday, hour })} onPointerDown={() => setAt({ weekday, hour })}>
                        <span
                          className={`block h-full min-h-7 rounded-[6px] ${active ? "ring-foreground ring-2" : ""}`}
                          style={{ background: tone(shade(orders)) }}
                        >
                          <span className="sr-only">{orders}</span>
                        </span>
                      </td>
                    );
                  })}
                </tr>
              ))}
            </tbody>
          </table>
          <div className="text-muted-foreground flex items-center justify-end gap-1 text-xs" aria-hidden>
            <span className="mr-1">No orders</span>
            {Array.from({ length: STEPS + 1 }, (_, step) => (
              <span key={step} className="size-3 rounded-[3px]" style={{ background: tone(step) }} />
            ))}
            <span className="ml-1">{ordersText(most)}</span>
          </div>
        </CardContent>
      )}
    </Card>
  );
}
