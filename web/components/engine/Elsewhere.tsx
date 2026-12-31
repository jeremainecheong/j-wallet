import { ChevronDownIcon } from "@/components/icons";
import { MACHINES, MEASURED } from "@/lib/demo/measured";

// Results from other machines. Each opens to where and how it was made.
export function Elsewhere() {
  return (
    <ul className="mt-8 divide-y divide-white/12 border-y border-white/12">
      {MEASURED.map(({ figure, what, how, command, on, when }) => (
        <li key={figure + what}>
          <details className="group">
            <summary className="focus-visible:ring-gold/60 grid cursor-pointer list-none grid-cols-[1fr_auto] items-center gap-x-5 gap-y-1 rounded-lg py-5 outline-none focus-visible:ring-[3px] md:grid-cols-[13rem_1fr_auto] [&::-webkit-details-marker]:hidden">
              <span className="font-display tabular text-2xl leading-none">{figure}</span>
              <span className="text-pretty max-md:col-start-1">{what}</span>
              <ChevronDownIcon className="size-5 transition-transform group-open:rotate-180 max-md:col-start-2 max-md:row-start-1 motion-reduce:transition-none" />
            </summary>
            <div className="text-vault-muted max-w-xl space-y-2 pb-7 text-[0.95rem] text-pretty md:ml-[14.25rem]">
              <p>{how}</p>
              <p>
                {MACHINES[on]}. {when}.
              </p>
              <p className="text-vault-foreground font-mono text-xs break-words">{command}</p>
            </div>
          </details>
        </li>
      ))}
    </ul>
  );
}
