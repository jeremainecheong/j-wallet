import { highlight, type TokenKind } from "@/lib/docs/highlight";
import { LANGUAGES } from "@/lib/docs/languages";
import type { Samples as SampleSet } from "@/lib/docs/samples";
import { CopyButton } from "./CopyButton";
import { SampleTabs } from "./SampleTabs";

// Code on navy, in either theme: white, with pale sage for the language's words and pale yellow for what is quoted.
const SHADE: Record<TokenKind, string | undefined> = {
  comment: "text-white/60",
  string: "text-[#f7e8ae]",
  keyword: "text-[#b9c8b1]",
  number: "text-[#f7e8ae]",
  plain: undefined,
};

export const PANEL = "dark bg-navy overflow-hidden rounded-[1.25rem]";

function Lines({ code, language }: { code: string; language: string }) {
  return (
    <pre
      tabIndex={0}
      className="overflow-x-auto px-5 pt-1 pb-5 font-mono text-[0.8125rem] leading-relaxed text-white/90 outline-none focus-visible:ring-2 focus-visible:ring-white/40 focus-visible:ring-inset"
    >
      <code>
        {highlight(code, language).map((token, i) =>
          SHADE[token.kind] ? (
            <span key={i} className={SHADE[token.kind]}>
              {token.text}
            </span>
          ) : (
            token.text
          ),
        )}
      </code>
    </pre>
  );
}

/** One block of code in one language. */
export function Code({ children, language = "bash", title }: { children: string; language?: string; title: string }) {
  const code = children.trim();
  return (
    <figure className={PANEL}>
      <div className="flex h-12 items-center justify-between pr-2 pl-5">
        <figcaption className="truncate text-xs font-medium text-white/70">{title}</figcaption>
        <CopyButton text={code} />
      </div>
      <Lines code={code} language={language} />
    </figure>
  );
}

/** The same code in several languages; the reader's choice holds across the site. */
export function Samples({ samples, label }: { samples: Partial<SampleSet>; label: string }) {
  const panes = LANGUAGES.filter(({ id }) => samples[id]).map(({ id, label: name }) => {
    const code = samples[id]!.trim();
    return { id, name, code, lines: <Lines code={code} language={id} /> };
  });
  return (
    <div className={PANEL}>
      <SampleTabs panes={panes} label={label} />
    </div>
  );
}
