// One picture for each story on /engineering. The figures are from docs/scorecard.md and docs/architecture, where each test is described.
import type { CSSProperties } from "react";
import busyCell from "@/lib/demo/cellsBusy.json";
import recording from "@/lib/demo/moveRecording.json";
import { cn } from "@/lib/utils";

const share = (n: number, of: number) => `${(n / of) * 100}%`;

function Picture({ says, children, className }: { /** What it shows, under it. */ says: React.ReactNode; children: React.ReactNode; className?: string }) {
  return (
    <figure className={className}>
      {children}
      <figcaption className="text-muted-foreground mt-5 text-sm text-pretty">{says}</figcaption>
    </figure>
  );
}

// The same question twice, the first answer lost on the way.
export function Answers() {
  const messages: { words: string; there: boolean; lost?: boolean; does?: string }[] = [
    { words: "Pay $6.50, key 7f3a", there: true, does: "Saves the payment and the key together" },
    { words: "Paid", there: false, lost: true },
    { words: "Pay $6.50, key 7f3a", there: true, does: "Knows the key, moves nothing" },
    { words: "Paid, the same answer", there: false },
  ];
  return (
    <Picture says="The signal drops before the first answer arrives. The phone asks again and gets the answer it missed.">
      <div className="flex justify-between font-medium">
        <span>Phone</span>
        <span>jwallet</span>
      </div>
      <ol className="border-foreground mt-3 border-x px-1 py-2">
        {messages.map(({ words, there, lost, does }, i) => (
          <li key={i} className="py-3">
            <p className={cn("px-3 text-[0.95rem]", !there && "text-right", lost && "text-muted-foreground")}>
              {words}
              {lost && ", but the signal is gone"}
            </p>
            <span aria-hidden className={cn("mt-2 flex items-center", !there && "flex-row-reverse", lost ? "text-muted-foreground" : "text-foreground")}>
              <span className={cn("h-0 border-t-[1.5px] border-current", lost ? "w-[45%] border-dashed" : "flex-1")} />
              {lost ? (
                <svg viewBox="0 0 12 12" className="mx-1 size-3">
                  <path d="M2 2l8 8M10 2l-8 8" stroke="currentColor" strokeWidth="1.5" />
                </svg>
              ) : (
                <svg viewBox="0 0 8 12" className={cn("-ml-px h-3 w-2", !there && "-mr-px ml-0 rotate-180")}>
                  <path d="M0 0l8 6-8 6z" fill="currentColor" />
                </svg>
              )}
            </span>
            {does && <p className="text-muted-foreground mt-2 px-3 text-right text-sm">{does}</p>}
          </li>
        ))}
      </ol>
    </Picture>
  );
}

// 85 by 65 is 5,525.
export function Dots() {
  return (
    <Picture says="Every dot is something a customer was told had gone through, while 65 things broke in ten minutes. All 5,525 are in the books, once each.">
      <svg viewBox="0 0 85 65" className="w-full" role="img" aria-label="5,525 dots, none missing">
        <defs>
          <pattern id="confirmed" width="1" height="1" patternUnits="userSpaceOnUse">
            <circle cx="0.5" cy="0.5" r="0.27" fill="var(--foreground)" />
          </pattern>
        </defs>
        <rect width="85" height="65" fill="url(#confirmed)" />
      </svg>
    </Picture>
  );
}

// From docs/scorecard.md, "Trying a new version first".
const PLANTED: [what: string, showed: string][] = [
  ["A fee rounded down", "A payment’s fee, one cent less"],
  ["Payments made together swap answers", "Somebody else’s fee"],
  ["A wallet that may go below zero", "“Paid” where it was “too little money”"],
  ["A payment that tells nobody", "The books: an event is missing"],
  ["A lookup that reads everything", "The same answers, 16 times slower"],
  ["An update that changes every shop’s rate", "A payment’s fee, one cent more"],
];

export function Planted() {
  return (
    <Picture says="Six of the 22 mistakes we put in on purpose, one at a time, and the first thing that differed. The trial noticed every one.">
      <table className="w-full text-[0.95rem] big-text:text-[4.2vw]">
        <thead>
          <tr className="border-foreground border-b align-bottom text-sm big-text:text-[3.6vw]">
            <th scope="col" className="w-1/2 pr-4 pb-2 text-left font-medium">What we broke in the new version</th>
            <th scope="col" className="pb-2 text-left font-medium">What gave it away</th>
          </tr>
        </thead>
        <tbody>
          {PLANTED.map(([what, showed]) => (
            <tr key={what} className="border-b align-top">
              <th scope="row" className="py-3 pr-4 text-left font-normal text-pretty">{what}</th>
              <td className="py-3 font-medium text-pretty">{showed}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </Picture>
  );
}

const ATTACKS: [string, boolean, boolean, boolean][] = [
  ["Add a cent to one side", true, true, true],
  ["Double a payment", false, true, true],
  ["Move it back a second", false, true, true],
  ["Send it to another account", false, true, true],
  ["Delete a payment", false, true, true],
  ["Slip in one nobody made", false, true, false],
  ["Change it and its hash", false, true, true],
  ["Cut it from both logs", false, true, true],
  ["Sign without the key", false, true, true],
  ["Steal the key, rewrite it all", false, false, true],
];

export function Tampering() {
  const seen = (yes: boolean) => (
    <td className="py-2.5 text-center">
      <span aria-hidden className={cn("inline-block size-3.5 rounded-full border-[1.5px] align-middle", yes ? "border-foreground bg-foreground" : "border-foreground/30")} />
      <span className="sr-only">{yes ? "Notices" : "Does not"}</span>
    </td>
  );
  return (
    <Picture says="Filled: it noticed. The customer had looked at the payment once before. The one invented payment was not theirs, so only the nightly check could see it.">
      <table className="w-full text-[0.95rem] big-text:text-[4.2vw]">
        <thead>
          <tr className="border-foreground border-b align-bottom text-sm big-text:text-[3.6vw]">
            <th scope="col" className="pb-2 text-left font-medium">What we did to the books</th>
            <th scope="col" className="w-[19%] px-1 pb-2 font-medium">Adding up</th>
            <th scope="col" className="w-[19%] px-1 pb-2 font-medium">Nightly check</th>
            <th scope="col" className="w-[19%] px-1 pb-2 font-medium">Your phone</th>
          </tr>
        </thead>
        <tbody>
          {ATTACKS.map(([what, sums, nightly, phone]) => (
            <tr key={what} className="border-b">
              <th scope="row" className="py-2.5 pr-3 text-left font-normal">{what}</th>
              {seen(sums)}
              {seen(nightly)}
              {seen(phone)}
            </tr>
          ))}
        </tbody>
      </table>
    </Picture>
  );
}

// What was stopped of the attacks that spread out (docs/scorecard.md, "Fraud across payments"), in per cent. Core alone stopped nothing.
const SPREAD_OUT: [string, number][] = [
  ["A stolen card, once at each of many shops", 90],
  ["Many accounts emptied from one network", 67],
  ["Card money gathered by one person, or handed out", 67],
  ["Money passed along from account to account", 60],
];

export function Thieves() {
  return (
    <Picture says="How much of what the thieves tried was stopped, in 20 made-up attacks of each kind. The ring is core by itself, the dot is core with Flink. In the first kind no honest guests were paying at the time, which makes it an easy one.">
      <ul className="space-y-6">
        {SPREAD_OUT.map(([name, stopped]) => (
          <li key={name}>
            <p className="flex items-baseline justify-between gap-4 text-[0.95rem]">
              <span>{name}</span>
              <span className="tabular shrink-0">
                <span className="text-muted-foreground">0% to </span>
                <span className="font-medium">{stopped}%</span>
              </span>
            </p>
            <span aria-hidden className="relative mx-1.5 mt-2 block h-4">
              <span className="bg-border absolute inset-x-0 top-1/2 h-px" />
              <span className="bg-foreground absolute top-1/2 left-0 h-0.5 -translate-y-1/2" style={{ width: share(stopped, 100) }} />
              <span className="border-foreground bg-background absolute top-1/2 left-0 size-3 -translate-1/2 rounded-full border-2" />
              <span className="bg-foreground absolute top-1/2 size-3 -translate-1/2 rounded-full" style={{ left: share(stopped, 100) }} />
            </span>
          </li>
        ))}
      </ul>
    </Picture>
  );
}

// Longest bar for the largest figure.
function Bars({ rows }: { rows: { name: string; figure: number; best?: boolean }[] }) {
  const most = Math.max(...rows.map(({ figure }) => figure));
  return (
    <ul className="space-y-6">
      {rows.map(({ name, figure, best }) => (
        <li key={name}>
          <p className="flex items-baseline justify-between gap-4">
            <span className="text-[0.95rem]">{name}</span>
            <span className="tabular font-medium">{figure.toLocaleString("en-US")}</span>
          </p>
          <span aria-hidden className={cn("mt-2 block h-5 rounded-r-[4px]", best ? "bg-foreground" : "bg-foreground/45")} style={{ width: share(figure, most) }} />
        </li>
      ))}
    </ul>
  );
}

export function Speeds() {
  const rows = [
    { name: "Each by itself", figure: 108 },
    { name: "Sharing the trip", figure: 681 },
    { name: "And writing less for each", figure: 754, best: true },
    { name: "The same, with 102 million lines in the books", figure: 447 },
  ];
  return (
    <Picture says="Payments a second in the middle one of three rounds, on one machine with 4 processors. The last bar is a separate test with years of business in the books.">
      <Bars rows={rows} />
    </Picture>
  );
}

export function Ledgers() {
  const rows = [
    { name: "CockroachDB, through our own code", figure: 3_770 },
    { name: "Our ledger, safe on two disks", figure: 38_990, best: true },
    { name: "Our ledger, on one disk like the database", figure: 55_534 },
  ];
  return (
    <Picture says="Payments written down a second with 300 people paying at once, on one machine with 4 processors. Only the books: who paid, who got it, and our fee.">
      <Bars rows={rows} />
    </Picture>
  );
}

// Median, slowest 1% and the target for that, in ms, with 8 people asking at once.
const PAGES: [string, number, number, number][] = [
  ["Opening the wallet", 73, 112, 250],
  ["Paying", 112, 211, 350],
  ["Sending money", 107, 247, 300],
  ["Opening a checkout link", 48, 77, 120],
  ["Paying at the till", 141, 213, 500],
  ["Paying a shop out at once", 164, 391, 600],
];

export function Years() {
  return (
    <Picture
      says={
        <>
          Milliseconds with 202 million ledger lines in the books and eight people asking at once. The filled dot is the middle one of all answers, the ring is where the slowest 1 in 100 begins, the stroke is the most we allow that ring.
        </>
      }
    >
      <ul className="space-y-5">
        {PAGES.map(([name, half, slow, most]) => (
          <li key={name}>
            <p className="flex items-baseline justify-between gap-4 text-[0.95rem]">
              <span>{name}</span>
              <span className="tabular">
                {half}
                <span className="text-muted-foreground"> / {slow}, target {most}</span>
              </span>
            </p>
            <span aria-hidden className="relative mt-2 block h-4">
              <span className="bg-border absolute inset-x-0 top-1/2 h-px" />
              <span className="bg-foreground absolute top-1/2 h-0.5 -translate-y-1/2" style={{ left: share(half, 610), width: share(slow - half, 610) }} />
              <span className="bg-foreground absolute top-1/2 size-3 -translate-1/2 rounded-full" style={{ left: share(half, 610) }} />
              <span className="border-foreground bg-background absolute top-1/2 size-3 -translate-1/2 rounded-full border-2" style={{ left: share(slow, 610) }} />
              <span className="bg-foreground absolute inset-y-0 w-0.5 -translate-x-1/2" style={{ left: share(most, 610) }} />
            </span>
          </li>
        ))}
      </ul>
    </Picture>
  );
}

// Answered within a second at the first try, in per cent.
const PACES = [
  { pace: 120, all: 100, paying: 100 },
  { pace: 150, all: 99.2, paying: 100 },
  { pace: 200, all: 65.7, paying: 100, before: 52 },
  { pace: 300, all: 39.4, paying: 80.2, before: 30 },
];

export function Busy() {
  const x = (pace: number) => ((pace - 120) / 180) * 100;
  const y = (part: number) => 100 - part;
  const line = (of: "all" | "paying") => PACES.map((one) => `${x(one.pace)},${y(one[of])}`).join(" ");
  const at = (pace: number, part: number): CSSProperties => ({ left: `${x(pace)}%`, top: `${y(part)}%` });
  return (
    <Picture says="Answered within a second at the first try, as more requests arrive. One machine can hold 150 a second. Hollow dots are payments before they went first.">
      <div className="grid grid-cols-[2.75rem_1fr] pt-7 pr-12">
        <div aria-hidden className="text-muted-foreground tabular relative h-64 text-xs md:h-72">
          {[100, 50, 0].map((part) => (
            <span key={part} className="absolute -translate-y-1/2" style={{ top: `${y(part)}%` }}>
              {part}%
            </span>
          ))}
        </div>
        <div aria-hidden className="relative h-64 md:h-72">
          {[0, 50].map((part) => (
            <span key={part} className="bg-border absolute inset-x-0 h-px" style={{ top: `${y(part)}%` }} />
          ))}
          <svg viewBox="0 0 100 100" preserveAspectRatio="none" className="absolute inset-0 size-full overflow-visible" fill="none">
            <polyline points={line("all")} stroke="var(--muted-foreground)" strokeWidth="2" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
            <polyline points={line("paying")} stroke="var(--foreground)" strokeWidth="3" strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
          </svg>
          {PACES.map(({ pace, all, paying, before }) => (
            <span key={pace}>
              <span className="bg-muted-foreground ring-background absolute size-2.5 -translate-1/2 rounded-full ring-2" style={at(pace, all)} />
              <span className="bg-foreground ring-background absolute size-3 -translate-1/2 rounded-full ring-2" style={at(pace, paying)} />
              {before && <span className="border-foreground bg-background absolute size-3 -translate-1/2 rounded-full border-2" style={at(pace, before)} />}
            </span>
          ))}
          <span className="absolute -translate-x-1/2 -translate-y-[1.9rem] font-medium whitespace-nowrap" style={at(200, 100)}>
            Payments 100%
          </span>
          <span className="absolute translate-x-3 -translate-y-1/2 font-medium" style={at(300, 80.2)}>
            80%
          </span>
          <span className="text-muted-foreground absolute translate-x-3 -translate-y-6 text-sm whitespace-nowrap" style={at(200, 65.7)}>
            Everything 66%
          </span>
          <span className="text-muted-foreground absolute translate-x-3 -translate-y-1/2 text-sm" style={at(300, 39.4)}>
            39%
          </span>
          <span className="absolute -translate-x-[calc(100%+0.75rem)] -translate-y-1/2 text-sm whitespace-nowrap" style={at(200, 52)}>
            52% before
          </span>
          <span className="absolute -translate-x-[calc(100%+0.75rem)] -translate-y-1/2 text-sm whitespace-nowrap" style={at(300, 30)}>
            30% before
          </span>
        </div>
        <span />
        <div aria-hidden className="text-muted-foreground tabular relative mt-3 h-5 text-xs">
          {PACES.map(({ pace }) => (
            <span key={pace} className="absolute -translate-x-1/2" style={{ left: `${x(pace)}%` }}>
              {pace}
            </span>
          ))}
        </div>
        <span />
        <p aria-hidden className="text-muted-foreground mt-1 text-xs">Requests a second</p>
      </div>
      <div className="sr-only">
      <table>
        <caption>Answered within a second at the first try</caption>
        <thead>
          <tr>
            <th scope="col">Requests a second</th>
            <th scope="col">Payments</th>
            <th scope="col">Payments before</th>
            <th scope="col">Everything</th>
          </tr>
        </thead>
        <tbody>
          {PACES.map(({ pace, all, paying, before }) => (
            <tr key={pace}>
              <th scope="row">{pace}</th>
              <td>{paying}%</td>
              <td>{before ? `${before}%` : "not measured"}</td>
              <td>{all}%</td>
            </tr>
          ))}
        </tbody>
      </table>
      </div>
    </Picture>
  );
}

type Wait = { what: string; from?: number; to?: number; says: string };

// How long nobody got an answer: from the best to the worst case, where there were several.
function Waits({ rows }: { rows: Wait[] }) {
  const most = Math.max(...rows.map(({ to = 0 }) => to));
  return (
    <ul>
      {rows.map(({ what, from = 0, to = 0, says }) => (
        <li key={what} className="border-b py-4 first:border-t">
          <p className="flex flex-wrap items-baseline justify-between gap-x-4 text-[0.95rem]">
            <span>{what}</span>
            <span className="font-medium">{says}</span>
          </p>
          <span aria-hidden className="relative mt-3 block h-2 overflow-hidden rounded-r-[4px]">
            {to === 0 && <span className="bg-foreground absolute inset-y-0 left-0 w-0.5" />}
            <span className="bg-foreground absolute inset-y-0 left-0" style={{ width: share(from || to, most) }} />
            {from > 0 && <span className="bg-foreground/45 absolute inset-y-0" style={{ left: share(from, most), width: share(to - from, most) }} />}
          </span>
        </li>
      ))}
    </ul>
  );
}

export function Lost() {
  return (
    <Picture says="How long anybody had to wait, at 30 requests a second, with three database servers and two copies of each service. No confirmed payment was lost in any of them.">
      <Waits
        rows={[
          { what: "The service that moves money, one of two copies", says: "Nobody noticed" },
          { what: "The service apps talk to, one of two copies", says: "Nobody noticed" },
          { what: "A database server, stopped for an upgrade", says: "Nobody noticed" },
          { what: "A database server, killed", from: 3, to: 5, says: "3 to 5 seconds" },
          { what: "A database server, cut off from the network", to: 6, says: "6 seconds" },
        ]}
      />
    </Picture>
  );
}

export function Regions() {
  return (
    <Picture says="How long nobody was told yes, at 20 requests a second, with three regions simulated on one machine. All 5,890 payments and transfers of the five runs were confirmed, each exactly once.">
      <Waits
        rows={[
          { what: "Jakarta, the deciding vote", says: "Nobody noticed" },
          { what: "Kuala Lumpur, next in line", says: "Nobody noticed" },
          { what: "Singapore, which leads", to: 6.3, says: "6.3 seconds" },
          { what: "Singapore, cut off but still running", to: 3.9, says: "3.9 seconds" },
          { what: "Singapore and Kuala Lumpur at once", to: 36.2, says: "36.2 seconds, until they were back" },
        ]}
      />
    </Picture>
  );
}

// The first switch in the recording of /demo/move: every payment that was under way around it.
const [SWITCH] = recording.switches;
const [FROM, TO] = [SWITCH.closed - 560, SWITCH.closed + 1060];
const UNDER_WAY = (recording.payments as [number, number, number][]).filter(([at, took]) => at + took > FROM && at < TO).sort(([a], [b]) => a - b);

export function Moving() {
  const height = UNDER_WAY.length * 10;
  const x = (at: number) => Math.max(0, Math.min(100, ((at - FROM) / (TO - FROM)) * 100));
  const [open, reopened] = [x(SWITCH.closed), x(SWITCH.closed + SWITCH.for)];
  const waited = UNDER_WAY.filter(([at, took, here]) => here && at + took > SWITCH.closed + SWITCH.for && at < SWITCH.closed + SWITCH.for).length;
  return (
    <Picture says={`A second and a half from a real run on ${new Date(recording.recorded).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "UTC" })}. Each line is a payment, from asking to paid. The dark ones are at the shop that moves, the pale ones at the shop next door. ${waited === 1 ? "One payment" : `${waited} payments`} arrived at the switch and waited, and all of them went through.`}>
      <div className="relative">
        <p className="relative h-7 text-sm">
          <span className="absolute font-medium whitespace-nowrap" style={{ left: `${open}%` }}>
            Switching, {SWITCH.for / 1000} s
          </span>
        </p>
        <svg viewBox={`0 0 100 ${height}`} preserveAspectRatio="none" className="h-72 w-full md:h-80" role="img" aria-label={`${UNDER_WAY.length} payments around the switch, none of them failed`}>
          <rect x={open} width={reopened - open} height={height} fill="var(--foreground)" opacity="0.09" />
          {UNDER_WAY.map(([at, took, here], i) => (
            <line key={`${at}-${i}`} x1={x(at)} x2={x(at + took)} y1={i * 10 + 5} y2={i * 10 + 5} stroke="var(--foreground)" opacity={here ? 1 : 0.35} strokeWidth="3.5" vectorEffect="non-scaling-stroke" />
          ))}
        </svg>
        <p className="text-muted-foreground relative flex justify-between border-t pt-2 text-xs">
          <span>The old database</span>
          <span>The new one</span>
        </p>
      </div>
    </Picture>
  );
}

// How busy each cell's database was in the recording of /demo/cells.
export function Load() {
  const [from, to] = [busyCell.phases[0].from / 1000, busyCell.phases.at(-1)!.to / 1000];
  const x = (at: number) => ((at - from) / (to - from)) * 100;
  const line = (cell: "a" | "b" | "c") => busyCell.load.filter(({ at }) => at >= from).map((row, i) => `${i ? "L" : "M"}${x(row.at).toFixed(2)} ${(100 - row[cell] * 100).toFixed(1)}`).join("");
  const first = x(busyCell.moves[0].at / 1000);
  return (
    <Picture says="How busy three databases were in a real run of a minute and a half. The dark line is the cell that got six times its customers, the pale ones are the other two. Each upright line is a shop that left it by itself.">
      <p className="relative h-7 text-sm">
        <span className="absolute font-medium whitespace-nowrap" style={{ left: `${first}%` }}>
          Shops leave
        </span>
      </p>
      <svg viewBox="0 0 100 100" preserveAspectRatio="none" className="h-64 w-full border-b md:h-72" role="img" aria-label="The busy cell rises to 91 percent, and comes down towards the others after three shops have left">
        {busyCell.moves.map(({ at }) => (
          <line key={at} x1={x(at / 1000)} x2={x(at / 1000)} y1="0" y2="100" stroke="var(--foreground)" opacity="0.3" vectorEffect="non-scaling-stroke" />
        ))}
        {(["b", "c", "a"] as const).map((cell) => (
          <path key={cell} d={line(cell)} fill="none" stroke="var(--foreground)" opacity={cell === "a" ? 1 : 0.35} strokeWidth={cell === "a" ? 3 : 2} strokeLinejoin="round" vectorEffect="non-scaling-stroke" />
        ))}
      </svg>
      <p className="text-muted-foreground flex justify-between pt-2 text-xs">
        <span>A normal day</span>
        <span>Six times the customers, up to the end</span>
      </p>
    </Picture>
  );
}
