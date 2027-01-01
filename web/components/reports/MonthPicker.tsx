"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useTransition } from "react";
import { ChevronLeft, ChevronRight } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { addMonths, dayText, startOfMonth } from "@/lib/reports/days";
import type { Month } from "@/lib/reports/period";

const BACK = 24;
const name = (day: string) => dayText(day, { month: "long", year: "numeric" });

// One month at a time, with the neighbours a tap away. query is kept as it is.
export function MonthPicker({ month, today, path, query = {} }: { month: Month; today: string; path: string; query?: Record<string, string> }) {
  const router = useRouter();
  const [pending, start] = useTransition();
  const href = (day: string) => `${path}?${new URLSearchParams({ ...query, month: day.slice(0, 7) })}`;
  const months = Array.from({ length: BACK }, (_, i) => addMonths(startOfMonth(today), -i));
  if (!months.includes(month.from)) months.push(month.from);
  const [before, after] = [addMonths(month.from, -1), addMonths(month.from, 1)];
  return (
    <div className="flex items-center gap-2 print:hidden" role="group" aria-label="Which month" aria-busy={pending}>
      <Button asChild variant="outline" size="icon">
        <Link href={href(before)} aria-label={name(before)} scroll={false}>
          <ChevronLeft />
        </Link>
      </Button>
      <Select value={month.from} onValueChange={(day) => start(() => router.push(href(day), { scroll: false }))}>
        <SelectTrigger aria-label="Month" className="big-text:w-auto big-text:min-w-0 big-text:flex-1 w-48 rounded-full pl-4 text-sm!">
          <SelectValue />
        </SelectTrigger>
        <SelectContent>
          {months.map((day) => (
            <SelectItem key={day} value={day}>
              {name(day)}
            </SelectItem>
          ))}
        </SelectContent>
      </Select>
      {after <= today && (
        <Button asChild variant="outline" size="icon">
          <Link href={href(after)} aria-label={name(after)} scroll={false}>
            <ChevronRight />
          </Link>
        </Button>
      )}
    </div>
  );
}
