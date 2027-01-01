"use client";

// What leaves next, on Home. Missing when nothing is planned.
import type { Schedule } from "@/graphql/schedules";
import { destination, nextDay } from "@/lib/schedules";
import { formatMoney } from "@/lib/money";
import { Section, TextButton } from "./parts";

export function PlannedPreview({ schedules, onAll }: { schedules: Schedule[]; onAll: () => void }) {
  const next = schedules.filter(({ paused, nextOn }) => !paused && nextOn).sort((a, b) => a.nextOn!.localeCompare(b.nextOn!)).slice(0, 3);
  const missed = schedules.filter(({ missedWhy }) => missedWhy).length;
  return (
    <Section title="Coming up" action={<TextButton onClick={onAll}>See all</TextButton>}>
      <button
        type="button"
        onClick={onAll}
        data-testid="coming-up"
        className="surface pressable hover:bg-accent/40 focus-visible:ring-ring/50 grid w-full grid-cols-1 gap-2 px-4 py-3.5 text-left text-sm outline-none focus-visible:ring-[3px]"
      >
        {next.map((schedule) => (
          <span key={schedule.id} className="flex gap-3 big-text:flex-wrap">
            <span className="text-muted-foreground w-24 shrink-0">{nextDay(schedule.nextOn!)}</span>
            <span className="min-w-0 flex-1 truncate font-medium">{schedule.note ?? destination(schedule)}</span>
            <span className="tabular font-semibold">{formatMoney(schedule.amount)}</span>
          </span>
        ))}
        {next.length === 0 && <span>Your planned payments are paused.</span>}
        {missed > 0 && <span className="text-warning">{missed === 1 ? "One did not go through" : `${missed} did not go through`}</span>}
      </button>
    </Section>
  );
}
