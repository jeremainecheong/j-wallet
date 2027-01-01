import Link from "next/link";
import { ArrowRight, ChevronDownIcon } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { MACHINES, MEASURED, type Measured } from "@/lib/demo/measured";
import { cn } from "@/lib/utils";
import { CHAPTERS, type Story } from "./stories";

const result = (id: string) => {
  const found = MEASURED.find((one) => one.id === id);
  if (!found) throw new Error(`No measured result called ${id}`);
  return found;
};
const told = new Set(CHAPTERS.flatMap(({ stories }) => stories.flatMap(({ results }) => results)));
const REST = MEASURED.filter(({ id }) => !told.has(id));

export function Stories() {
  return (
    <>
      <section aria-labelledby="marvels" className="mx-auto max-w-6xl px-5 pt-20 md:pt-32">
        <h2 id="marvels" className="font-display max-w-3xl text-[2.6rem] leading-[0.94] text-balance md:text-[4rem]">
          The marvels are what you never notice
        </h2>
        <ul className="mt-10 grid gap-x-16 md:mt-14 md:grid-cols-2">
          {CHAPTERS.flatMap(({ stories }) => stories).map(({ id, title, results }) => (
            <li key={id} className="border-t">
              <a href={`#${id}`} className="group focus-visible:ring-ring/50 flex items-baseline justify-between gap-5 rounded-lg py-4 outline-none focus-visible:ring-[3px] big-text:flex-col big-text:gap-1">
                <span className="text-lg leading-snug text-balance underline-offset-4 group-hover:underline">{title}</span>
                <span className="text-muted-foreground tabular shrink-0">{result(results[0]).figure}</span>
              </a>
            </li>
          ))}
        </ul>
      </section>
      {CHAPTERS.map(({ title, stories }) => (
        <section key={title} aria-label={title} className="mx-auto max-w-6xl px-5 pt-20 md:pt-32">
          <h2 className="font-display text-[2.6rem] leading-[0.94] text-balance md:text-[4rem]">{title}</h2>
          <div className="mt-10 md:mt-16">
            {stories.map((story) => (
              <Told key={story.id} story={story} />
            ))}
          </div>
        </section>
      ))}
      {REST.length > 0 && (
        <section aria-labelledby="more-results" className="mx-auto max-w-6xl px-5 pt-20 md:pt-32">
          <h2 id="more-results" className="font-display text-[2rem] leading-[0.97] md:text-[2.75rem]">Also measured</h2>
          <div className="mt-8 grid gap-x-16 gap-y-10 md:grid-cols-2">
            {REST.map((one) => (
              <Result key={one.id} result={one} />
            ))}
          </div>
        </section>
      )}
    </>
  );
}

function Told({ story: { id, title, trouble, did, picture: Picture, results, try: go, credits } }: { story: Story }) {
  return (
    <article id={id} aria-labelledby={`${id}-title`} className="grid scroll-mt-6 grid-cols-1 gap-x-20 gap-y-10 border-t py-12 md:py-20 lg:grid-cols-2">
      <div className="max-w-xl">
        <h3 id={`${id}-title`} className="font-display text-[1.9rem] leading-[0.98] text-balance md:text-[2.4rem]">
          {title}
        </h3>
        <p className="mt-5 text-lg leading-relaxed text-pretty">{trouble}</p>
        {did.map((paragraph) => (
          <p key={paragraph.slice(0, 24)} className="text-muted-foreground mt-4 leading-relaxed text-pretty">
            {paragraph}
          </p>
        ))}
        {go && (
          <Button asChild size="lg" className="mt-7">
            <Link href={go.href}>
              {go.text}
              <ArrowRight />
            </Link>
          </Button>
        )}
      </div>
      <div className="min-w-0 lg:row-span-2">
        <Picture />
        <div className={cn("mt-10 grid gap-x-8 gap-y-8", results.length > 1 && "sm:grid-cols-2")}>
          {results.map((one) => (
            <Result key={one} result={result(one)} />
          ))}
        </div>
      </div>
      {credits && (
        <p className="text-muted-foreground max-w-xl text-sm leading-relaxed text-pretty">
          The idea comes from{" "}
          {credits.map(({ title: name, by, href }, i) => (
            <span key={href}>
              {i > 0 && " and "}
              <a href={href} target="_blank" rel="noreferrer" className="text-foreground underline underline-offset-4">
                {name}
              </a>
              , by {by}
            </span>
          ))}
          .
        </p>
      )}
    </article>
  );
}

function Result({ result: { figure, what, how, command, on, when } }: { result: Measured }) {
  return (
    <div>
      <p className="font-display tabular text-[2.75rem] leading-none big-text:text-[12vw]">{figure}</p>
      <p className="mt-3 max-w-md text-pretty">{what}</p>
      <details className="group mt-3">
        <summary className="text-muted-foreground hover:text-foreground focus-visible:ring-ring/50 flex w-fit cursor-pointer list-none items-center gap-1.5 rounded py-1 text-sm outline-none focus-visible:ring-[3px] [&::-webkit-details-marker]:hidden">
          How we measured it
          <span className="sr-only">: {figure}</span>
          <ChevronDownIcon className="size-4 transition-transform group-open:rotate-180 motion-reduce:transition-none" />
        </summary>
        <div className="text-muted-foreground max-w-md space-y-2 pt-2 text-sm leading-relaxed text-pretty">
          <p>{how}</p>
          <p>
            {MACHINES[on]}. {when}.
          </p>
          <p className="text-foreground font-mono text-xs break-words">{command}</p>
        </div>
      </details>
    </div>
  );
}
