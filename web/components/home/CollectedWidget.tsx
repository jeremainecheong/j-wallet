"use client";

import { TrendChart } from "@/components/charts/TrendChart";
import { RollingMoney } from "@/components/motion/RollingMoney";
import { restMoney } from "@/lib/merchant/format";

// Twelve sample days of people coming back to a small shop. Run a finger along the line to read each one.
const DAYS = [6200, 9850, 7400, 12100, 10950, 15800, 13300, 11600, 14250, 18900, 16400, 19300];
const POINTS = DAYS.map((value, i) => ({ label: `Day ${i + 1}`, value, display: restMoney(value, "usd") }));
const TOTAL = DAYS.reduce((sum, day) => sum + day, 0);

export function CollectedWidget() {
  return (
    <div className="bg-card text-card-foreground w-[min(28rem,calc(100vw-5rem))] rounded-3xl p-6 shadow-[0_30px_60px_-30px_oklch(0_0_0/0.6)] md:p-7">
      <TrendChart points={POINTS} label="Sales to returning customers each day" className="mt-6 h-28 cursor-crosshair">
        {(day) => (
          <>
            <div className="flex items-start justify-between gap-4">
              <span className="text-muted-foreground text-sm">Returning customers{day ? `, ${day.label.toLowerCase()}` : ""}</span>
              <span className="bg-foreground text-background rounded-full px-3 py-1 text-xs font-medium">212 visits</span>
            </div>
            <RollingMoney
              amount={{ amountMinor: String(day?.value ?? TOTAL), currency: "USD" }}
              className="mt-1 text-[2.8rem] leading-none font-semibold tracking-tight"
            />
          </>
        )}
      </TrendChart>
      <div className="text-muted-foreground mt-3 flex justify-between text-xs">
        <span>Day 1</span>
        <span>Day 12</span>
      </div>
    </div>
  );
}
