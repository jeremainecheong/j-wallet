import { MACHINES, MEASURED } from "@/lib/demo/measured";

// Results from other machines, each with where and how it was made.
export function Elsewhere() {
  return (
    <ul className="mt-10 divide-y divide-white/12 border-y border-white/12">
      {MEASURED.map(({ figure, what, how, command, on, when }) => (
        <li key={figure + what} className="grid gap-x-10 gap-y-2 py-7 md:grid-cols-[14rem_1fr_17rem]">
          <p className="font-display tabular text-3xl leading-none">{figure}</p>
          <div className="max-w-lg">
            <p className="font-medium text-pretty">{what}</p>
            <p className="text-vault-muted mt-1.5 text-[0.95rem] text-pretty">{how}</p>
          </div>
          <div className="text-vault-muted text-sm">
            <p className="text-pretty">{MACHINES[on]}. {when}.</p>
            <p className="text-vault-foreground mt-1.5 font-mono text-xs break-words">{command}</p>
          </div>
        </li>
      ))}
    </ul>
  );
}
