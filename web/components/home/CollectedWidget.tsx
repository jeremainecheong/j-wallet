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
    <div className="w-full">
      <TrendChart points={POINTS} label="Sales to returning customers each day" className="text-chart-1 mt-8 h-44 cursor-crosshair md:h-64">
        {(day) => (
          <>
            <div className="flex items-start justify-between gap-4">
              <span className="text-muted-foreground text-sm">Returning customers{day ? `, ${day.label.toLowerCase()}` : ""}</span>
              <span className="text-muted-foreground text-sm">212 visits</span>
            </div>
            <RollingMoney
              amount={{ amountMinor: String(day?.value ?? TOTAL), currency: "USD" }}
              className="mt-2 text-[2.8rem] leading-none font-semibold tracking-tight big-text:text-[13vw] md:text-[3.6rem]"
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
