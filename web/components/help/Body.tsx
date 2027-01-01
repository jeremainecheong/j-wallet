import Link from "next/link";
import { Fragment } from "react";
import { slugify } from "@/lib/docs/slug";
import type { Block } from "@/lib/help/articles";

/** An article's text. */
export function Body({ blocks }: { blocks: Block[] }) {
  return (
    <div className="max-w-[42.5rem] space-y-5 text-[1.0625rem] leading-7">
      {blocks.map((block, i) => (
        <Part key={i} block={block} />
      ))}
    </div>
  );
}

function Part({ block }: { block: Block }) {
  if (typeof block === "string") return <p className="text-pretty">{words(block)}</p>;
  if ("heading" in block) {
    return (
      <h2 id={slugify(block.heading)} className="font-display scroll-mt-20 pt-7 text-[1.6rem] leading-[1.02]">
        {block.heading}
      </h2>
    );
  }
  if ("note" in block) return <p className="bg-vault rounded-[0.875rem] px-5 py-4 font-medium text-pretty">{words(block.note)}</p>;
  if ("steps" in block) {
    return (
      <ol className="space-y-4 [counter-reset:step]">
        {block.steps.map((step) => (
          <li key={step} className="relative pl-12 text-pretty [counter-increment:step]">
            <span aria-hidden className="bg-primary text-primary-foreground tabular absolute top-0 left-0 grid size-7 place-items-center rounded-full text-sm font-semibold before:content-[counter(step)]" />
            {words(step)}
          </li>
        ))}
      </ol>
    );
  }
  return (
    <ul className="marker:text-muted-foreground list-disc space-y-2.5 pl-5">
      {block.list.map((item) => (
        <li key={item} className="text-pretty">
          {words(item)}
        </li>
      ))}
    </ul>
  );
}

// [words](/path) becomes a link.
function words(text: string) {
  return text.split(/(\[[^\]]+\]\([^)]+\))/).map((piece, i) => {
    const link = piece.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
    if (!link) return <Fragment key={i}>{piece}</Fragment>;
    return (
      <Link key={i} href={link[2]} className="decoration-foreground/40 hover:decoration-foreground font-medium underline underline-offset-4">
        {link[1]}
      </Link>
    );
  });
}
