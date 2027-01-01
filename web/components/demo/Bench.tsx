import { ViewTransition } from "react";
import { cn } from "@/lib/utils";

/** What moves in a demo plays on a navy stage, where lines and dots read best. One a page, and the page around it is white. */
export const STAGE = "dark bg-navy stage overflow-clip rounded-[1.75rem]";

// The stage with the words and the one button beside it. On a phone the stage comes first, and the words are a card that stays at
// the bottom. With text at double size that card would cover the stage, so it comes after it. On a phone held sideways it would
// cover it too, so there the two stand beside each other.
export function Bench({ words, stage, className, children }: { words: React.ReactNode; /** The name it shares with the tile that leads here, which grows into it. */ stage?: string; className?: string; children: React.ReactNode }) {
  const floor = (
    <div className={cn(STAGE, "flex min-w-0 flex-col justify-center p-4 max-lg:order-1 max-lg:mb-3 sm:p-8 sideways:order-2 sideways:mb-0 sideways:p-5 lg:min-h-[max(35rem,calc(100dvh-10rem))]", className)}>{children}</div>
  );
  return (
    <main className="mx-auto grid w-full max-w-[84rem] flex-1 grid-rows-[1fr_auto] gap-x-12 px-3 pb-3 sm:px-5 sideways:grid-cols-[18.5rem_minmax(0,1fr)] sideways:grid-rows-1 sideways:gap-x-3 lg:grid-cols-[22.5rem_minmax(0,1fr)] lg:grid-rows-1 lg:items-center lg:pb-8">
      <div className="max-lg:bg-card z-10 max-lg:sticky max-lg:bottom-3 big-text:static max-lg:order-2 max-lg:rounded-[1.75rem] max-lg:border max-lg:p-5 max-lg:shadow-[0_-16px_44px_-20px_#1f2e4a66] sideways:top-3 sideways:bottom-auto sideways:order-1 sideways:self-start sideways:p-4 sideways:shadow-none">{words}</div>
      {stage ? (
        <ViewTransition name={stage} share="grow" default="none">
          {floor}
        </ViewTransition>
      ) : (
        floor
      )}
    </main>
  );
}
