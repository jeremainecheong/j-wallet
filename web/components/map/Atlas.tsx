"use client";

import { corners, drawn, PLACES, SIZE, WIRES, wireBetween, ZONES, type Layout, type PlaceId, type ZoneId } from "@/lib/demo/map";
import { timed, type Step } from "@/lib/demo/trip";
import { cn } from "@/lib/utils";
import { Face } from "./Tile";

/** How long one leg of the way takes to walk, in milliseconds. */
export const LEG = 520;

const PATHS = Object.fromEntries((Object.keys(SIZE) as Layout[]).map((layout) => [layout, WIRES.map((wire) => drawn(corners(wire, layout)))])) as Record<Layout, string[]>;

// Which parts belong together, drawn as a faint frame on the wide map. The tall one has no room for it.
const FRAMES: { zone: ZoneId; at: [x: number, y: number, width: number, height: number]; /** The middle of its name, where no wire crosses the frame. */ name: number }[] = [
  { zone: "door", at: [148, 352, 314, 358], name: 250 },
  { zone: "work", at: [428, 26, 478, 316], name: 665 },
  { zone: "money", at: [564, 352, 342, 156], name: 775 },
  { zone: "checks", at: [564, 542, 342, 168], name: 735 },
  { zone: "news", at: [920, 352, 160, 530], name: 1000 },
  { zone: "watch", at: [1104, 352, 132, 156], name: 1170 },
];

// The parts and the wires between them. The steps up to the one being told are lit, and the payment walks along that one's way.
export function Atlas({ layout, steps, at, chosen, choose, className }: { layout: Layout; steps: Step[]; at: number; chosen: PlaceId | null; /** What pressing a part does. Without it they are only to look at. */ choose?: (id: PlaceId) => void; className?: string }) {
  const { width, height } = SIZE[layout];
  const step = steps[at];
  const told = steps.slice(0, at + 1);
  // When the payment first came by.
  const first = new Map<PlaceId, number>();
  for (const { way, at: when } of told) for (const id of way) if (!first.has(id)) first.set(id, when);
  const walked = new Set(told.slice(0, -1).flatMap(({ way }) => way.slice(1).map((id, i) => wireBetween(way[i], id).index)));
  const legs = step ? step.way.slice(1).map((id, i) => ({ ...wireBetween(step.way[i], id), turn: i })) : [];
  const arrives = (id: PlaceId) => Math.max(step?.way.indexOf(id) ?? 0, 0) * LEG;

  const Part = choose ? "button" : "div";

  return (
    <div className={cn("@container relative", className)} style={{ aspectRatio: `${width} / ${height}` }}>
      <svg viewBox={`0 0 ${width} ${height}`} aria-hidden className="absolute inset-0 size-full overflow-visible" fill="none">
        {layout === "wide" &&
          FRAMES.map(({ zone, at: [x, y, w, h] }) => (
            <g key={zone}>
              <rect x={x} y={y} width={w} height={h} rx="22" fill="white" fillOpacity="0.035" stroke="white" strokeOpacity="0.14" />
            </g>
          ))}
        {PATHS[layout].map((d, i) => (
          <path key={i} d={d} stroke={walked.has(i) ? "var(--gold)" : "white"} strokeWidth={layout === "wide" ? 1.5 : 1.25} strokeOpacity={walked.has(i) ? 0.75 : 0.26} className="transition-[stroke-opacity] duration-500" />
        ))}
        {step && (
          <g key={`${step.key}-${at}`}>
            {legs.map(({ index, back, turn }) => (
              <g key={turn} style={{ "--turn": `${turn * LEG}ms`, "--leg": `${LEG}ms` } as React.CSSProperties}>
                <path d={PATHS[layout][index]} pathLength="1" stroke="var(--gold)" strokeWidth="2" className={back ? "map-fill-back" : "map-fill"} />
                <path d={PATHS[layout][index]} pathLength="1" stroke="var(--gold)" strokeWidth="6" strokeLinecap="round" className={cn("map-comet", back && "map-back")} />
              </g>
            ))}
          </g>
        )}
      </svg>
      <ul aria-label="The parts of jwallet">
        {PLACES.map(({ id, name, made, ...spots }) => {
          const [x, y] = spots[layout];
          const now = step?.way.includes(id) ?? false;
          const been = first.has(id);
          return (
            <li key={id} className="absolute w-[9.7cqw] max-lg:w-[31cqw]" style={{ left: `${(x / width) * 100}%`, top: `${(y / height) * 100}%` }}>
              <Part
                {...(choose && { type: "button", "aria-pressed": chosen === id, onClick: () => choose(id) })}
                className="group absolute top-0 left-0 flex w-[11cqw] -translate-x-1/2 flex-col items-center outline-none max-lg:w-[32cqw]"
                style={{ marginTop: layout === "wide" ? "-2.9cqw" : "-7.5cqw" }}
              >
                <span
                  key={now ? `${at}` : "rest"}
                  data-state={now ? "now" : been ? "been" : "rest"}
                  className={cn(
                    "map-tile group-focus-visible:ring-gold/60 @container relative grid size-[5.8cqw] place-items-center rounded-[28%] border group-focus-visible:ring-[3px] max-lg:size-[15cqw]",
                    id === "you" && "rounded-full border-transparent",
                    chosen === id && "outline-2 outline-offset-4 outline-gold",
                  )}
                  style={{ "--arrives": `${arrives(id)}ms` } as React.CSSProperties}
                >
                  <Face id={id} />
                </span>
                <span className={cn("mt-1.5 text-xs leading-4 font-medium whitespace-nowrap transition-colors duration-500 big-text:text-[4vw] big-text:leading-none", layout === "wide" && "max-xl:text-[0.6875rem] xl:text-sm xl:leading-5", been ? "text-vault-foreground" : "text-vault-muted")}>{name}</span>
                <span className="text-vault-muted hidden text-xs leading-4 whitespace-nowrap xl:block">{been ? <span className="tabular">{timed(first.get(id)!)}</span> : made}</span>
              </Part>
            </li>
          );
        })}
      </ul>
      {layout === "wide" &&
        FRAMES.map(({ zone, at: [, y], name }) => (
          <p key={zone} aria-hidden className="text-vault-muted absolute -translate-x-1/2 -translate-y-1/2 rounded-full bg-(--vault) px-2.5 py-0.5 text-xs whitespace-nowrap max-xl:px-1.5 max-xl:text-[0.625rem]" style={{ left: `${(name / width) * 100}%`, top: `${(y / height) * 100}%` }}>
            {ZONES[zone]}
          </p>
        ))}
    </div>
  );
}
