import { memo } from "react";
import { REGIONS, type Answer, type RegionId } from "@/lib/demo/region";
import { cn } from "@/lib/utils";
import { LAND, spot } from "./sea";

// The part of the grid that is shown.
const VIEW = { x: 6, y: 4, w: 43, h: 37 };
const PLACES = REGIONS.map((region) => ({ ...region, ...spot(region.north, region.east) }));
const [SINGAPORE, KUALA_LUMPUR, JAKARTA] = PLACES;
const CABLES = [
  { ends: [0, 1], ms: 8, path: `M${SINGAPORE.x} ${SINGAPORE.y}L${KUALA_LUMPUR.x} ${KUALA_LUMPUR.y}`, x: 21.9, y: 13.6 },
  { ends: [0, 2], ms: 17, path: `M${SINGAPORE.x} ${SINGAPORE.y}Q29.5 25 ${JAKARTA.x} ${JAKARTA.y}`, x: 30.2, y: 25.4 },
  { ends: [1, 2], ms: 26, path: `M${KUALA_LUMPUR.x} ${KUALA_LUMPUR.y}Q17.5 28 ${JAKARTA.x} ${JAKARTA.y}`, x: 18.4, y: 27.6 },
];
const at = (x: number, y: number) => ({ left: `${((x - VIEW.x) / VIEW.w) * 100}%`, top: `${((y - VIEW.y) / VIEW.h) * 100}%` });

const Land = memo(function Land() {
  return <path d={LAND} stroke="var(--gold)" strokeOpacity="0.3" strokeWidth="0.46" strokeLinecap="round" />;
});

/** Three regions where they are, and a ring for everybody who has just been told yes. */
export function Sea({ lost, leads, answers, ms }: { lost: RegionId | null; leads: number | null; answers: Answer[]; ms: number }) {
  const gone = (i: number) => REGIONS[i].id === lost && ms >= 0;
  const rings = answers.filter(([, confirmed]) => confirmed <= ms && confirmed > ms - 700).slice(-10);
  return (
    <div className="relative mx-auto w-full max-w-[calc(40dvh*43/37)] sideways:mt-8 sideways:max-w-[calc(50dvh*43/37)] lg:max-w-[calc(58dvh*43/37)]" style={{ aspectRatio: `${VIEW.w} / ${VIEW.h}` }}>
      <svg viewBox={`${VIEW.x} ${VIEW.y} ${VIEW.w} ${VIEW.h}`} fill="none" aria-hidden className="size-full [mask-image:radial-gradient(closest-side,black_72%,transparent)]">
        <Land />
      </svg>
      <svg viewBox={`${VIEW.x} ${VIEW.y} ${VIEW.w} ${VIEW.h}`} fill="none" aria-hidden className="absolute inset-0 size-full overflow-visible">
        {CABLES.map(({ ends, path }) => (
          <path key={path} d={path} stroke="white" strokeWidth="0.13" className="transition-opacity duration-300" opacity={ends.some(gone) ? 0.12 : 0.6} strokeDasharray={ends.some(gone) ? "0.4 0.6" : undefined} />
        ))}
        {rings.map(([asked, confirmed, by]) => {
          const age = (ms - confirmed) / 700;
          return <circle key={`${asked}-${confirmed}`} cx={PLACES[by].x} cy={PLACES[by].y} r={1.3 + age * 1.8} stroke="var(--gold)" strokeWidth="0.16" opacity={(1 - age) * 0.8} />;
        })}
        {PLACES.map(({ id, x, y }, i) => (
          <circle
            key={id}
            cx={x}
            cy={y}
            r="1.15"
            stroke={leads === i && !gone(i) ? "var(--gold)" : "white"}
            strokeWidth="0.16"
            strokeDasharray={gone(i) ? "0.45 0.45" : undefined}
            fill={leads === i && !gone(i) ? "var(--gold)" : "var(--vault)"}
            className="transition-[fill,opacity] duration-300"
            opacity={gone(i) ? 0.5 : 1}
          />
        ))}
      </svg>
      {CABLES.map(({ ends, ms: trip, x, y }) => (
        <span key={trip} className={cn("text-vault-muted tabular absolute text-xs whitespace-nowrap transition-opacity duration-300 max-lg:hidden", trip === 26 && "-translate-x-full", ends.some(gone) && "opacity-30")} style={at(x, y)}>
          {trip} ms
        </span>
      ))}
      <ul>
        {PLACES.map(({ id, name, role, x, y }, i) => (
          <li key={id} className={cn("absolute text-sm leading-tight whitespace-nowrap big-text:text-[4.4vw] lg:text-base", id === "kuala-lumpur" ? "max-lg:-translate-x-1/2 max-lg:-translate-y-[165%] max-lg:text-center lg:-translate-x-full lg:-translate-y-1/2 lg:pr-12 lg:text-right" : "-translate-y-1/2 pl-5 lg:pl-12")} style={at(x, y)}>
            <span className={cn("block font-medium transition-opacity duration-300", gone(i) && "line-through opacity-50")}>{name}</span>
            <span className="text-vault-muted text-xs big-text:text-[3.6vw] big-text:leading-tight lg:text-sm">{gone(i) ? "Lost" : leads === i ? "Leads" : i === 0 ? "Not leading" : role}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}
