import { More } from "@/components/demo/More";
import { CheckCircle2 } from "@/components/icons";

const SEEN = [
  { title: "You pay once.", text: "However often the button is pressed or an answer gets lost." },
  { title: "Not a cent goes missing.", text: "Money only ever moves from one line to another, and the lines are added up again." },
  { title: "Nobody rewrites the past.", text: "Your own phone would notice." },
  { title: "The shop never closes.", text: "Not even to change the database under it." },
];

// What the four things have shown, and where to go from here.
export function End() {
  return (
    <main className="mx-auto w-full max-w-6xl px-5 pt-6 pb-20 md:pt-14 md:pb-28">
      <h1 className="font-display rise-in text-[2.6rem] leading-[1.04] text-balance md:text-[4.25rem]">
        That is what <em className="text-foil">keeps the money right.</em>
      </h1>
      <ul className="mt-10 grid gap-x-10 gap-y-7 sm:grid-cols-2 md:mt-14 lg:grid-cols-4">
        {SEEN.map(({ title, text }, i) => (
          <li key={title} className="rise-in border-t border-white/12 pt-5" style={{ "--i": i + 1 } as React.CSSProperties}>
            <CheckCircle2 className="size-6" />
            <p className="mt-3 text-lg leading-snug font-medium text-balance">{title}</p>
            <p className="text-vault-muted mt-1.5 text-[0.95rem] text-pretty">{text}</p>
          </li>
        ))}
      </ul>
      <div className="mt-16 border-t border-white/12 pt-14 md:mt-24 md:pt-20">
        <More title="Now look around" />
      </div>
    </main>
  );
}
