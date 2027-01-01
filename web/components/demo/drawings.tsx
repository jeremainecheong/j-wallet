import { cn } from "@/lib/utils";

// Small line drawings of what there is to try.
export const SIDE = 72;
const line = { fill: "none", stroke: "currentColor", strokeWidth: 1, vectorEffect: "non-scaling-stroke" } as const;

// Its lines are the colour of the words around it, and what is hollow shows --under, the colour of its ground.
export const Drawing = ({ children, className }: { children: React.ReactNode; className?: string }) => (
  <svg aria-hidden viewBox={`0 0 ${SIDE} ${SIDE}`} className={cn("[--under:var(--background)] [&_*]:[stroke-width:1.5]", className)}>
    {children}
  </svg>
);

// Everybody pays everybody: twelve seats and the lines between them.
export function Rosette() {
  const seat = (i: number, radius: number) => {
    const angle = (i / 12) * Math.PI * 2;
    return [(36 + Math.cos(angle) * radius).toFixed(2), (36 + Math.sin(angle) * radius).toFixed(2)].join(" ");
  };
  return (
    <g {...line}>
      {[3, 4, 5].map((far) => Array.from({ length: 12 }, (_, i) => <path key={`${far}-${i}`} opacity={0.65} d={`M${seat(i, 30)}Q${seat(i + far / 2, 12)} ${seat(i + far, 30)}`} />))}
      {Array.from({ length: 12 }, (_, i) => {
        const [x, y] = seat(i, 32).split(" ");
        return <circle key={i} cx={x} cy={y} r="2" fill="currentColor" stroke="none" />;
      })}
    </g>
  );
}

// Two databases, and a shop between them.
export function Across() {
  const stack = (x: number) => (
    <g key={x} {...line}>
      <ellipse cx={x} cy="24" rx="12" ry="4.5" />
      {[24, 36, 48].map((y) => (
        <path key={y} d={`M${x - 12} ${y}v12a12 4.5 0 0 0 24 0v-12`} />
      ))}
    </g>
  );
  return (
    <>
      {stack(15)}
      {stack(57)}
      <path {...line} strokeDasharray="1.5 3" d="M15 15C22 3 50 3 57 15" />
      <circle cx="36" cy="6" r="4.5" fill="currentColor" />
    </>
  );
}

// Eight payments under one seal, one of them wrong.
export function Seals() {
  return (
    <g {...line}>
      {[8, 4, 2, 1].map((count, row) => {
        const width = 64 / count;
        return Array.from({ length: count }, (_, i) => {
          const wrong = i === Math.floor(5 / 2 ** row);
          return <rect key={`${row}-${i}`} x={4 + i * width + 1} y={54 - row * 14} width={width - 2} height="10" rx="1.5" fill={wrong ? "currentColor" : "none"} />;
        });
      })}
    </g>
  );
}

// One payment passing through the parts.
export function Trip() {
  const parts: [number, number][] = [[10, 36], [36, 14], [36, 36], [36, 58], [62, 24], [62, 48]];
  return (
    <g {...line}>
      <path d="M10 36h26M36 14v44M36 24h26M36 48h26" opacity={0.65} />
      {parts.map(([x, y], i) => (
        <rect key={i} x={x - 6} y={y - 6} width="12" height="12" rx="3.5" fill={i === 0 || i === 2 ? "currentColor" : "var(--under)"} />
      ))}
    </g>
  );
}

// Three cells with shops in them, one of them dark.
export function Honeycomb() {
  const cells: [number, number, boolean][] = [[36, 20, false], [20, 48, true], [52, 48, false]];
  const edge = (x: number, y: number) => Array.from({ length: 6 }, (_, i) => `${(x + Math.sin((i * Math.PI) / 3) * 16).toFixed(1)} ${(y - Math.cos((i * Math.PI) / 3) * 16).toFixed(1)}`).join("L");
  return (
    <g {...line}>
      {cells.map(([x, y, dark]) => (
        <g key={x} opacity={dark ? 0.5 : 1}>
          <path d={`M${edge(x, y)}Z`} strokeDasharray={dark ? "2 3" : undefined} />
          {[-5, 5].map((side) => (
            <circle key={side} cx={x + side} cy={y} r="2.5" fill={dark ? "none" : "currentColor"} />
          ))}
        </g>
      ))}
    </g>
  );
}

export function Page() {
  return (
    <g {...line}>
      <rect x="4" y="10" width="64" height="52" rx="4" />
      <path d="M4 20h64M12 30h26M12 36h20" />
      <rect x="44" y="28" width="16" height="16" rx="1.5" />
      <rect x="12" y="46" width="24" height="9" rx="4.5" fill="currentColor" />
    </g>
  );
}

// Money from hand to hand, stopped before the last.
export function Chain() {
  return (
    <>
      <path {...line} d="M10 50h34" />
      <path {...line} strokeDasharray="1.5 3" d="M52 50h8" />
      <path {...line} d="M10 43C10 22 28 14 32 14M27 43C27 30 32 24 34 19M44 43C44 30 40 24 38 19" opacity={0.65} />
      <circle {...line} cx="36" cy="13" r="5.5" />
      <circle cx="36" cy="13" r="1.8" fill="currentColor" />
      {[10, 27, 44, 62].map((x) => (
        <circle key={x} {...line} cx={x} cy="50" r="6" fill={x === 44 ? "currentColor" : "var(--under)"} />
      ))}
    </>
  );
}

// Two fields of dots, one of them full long before the other.
export function Lanes() {
  return (
    <>
      {[12, 42].map((top, lane) =>
        Array.from({ length: 30 }, (_, i) => {
          const full = lane === 1 || i < 4;
          return <circle key={`${lane}-${i}`} cx={9 + (i % 10) * 6} cy={top + Math.floor(i / 10) * 8} r="2" fill="currentColor" opacity={full ? 1 : 0.22} />;
        }),
      )}
    </>
  );
}

// Three places that know of each other, and one of them gone.
export function Islands() {
  return (
    <>
      <path d="M16 18L56 30" stroke="currentColor" fill="none" />
      <path d="M16 18L42 60M56 30L42 60" stroke="currentColor" strokeDasharray="2 3" opacity="0.6" fill="none" />
      <circle cx="16" cy="18" r="8" fill="currentColor" />
      <circle cx="56" cy="30" r="8" fill="var(--under)" stroke="currentColor" />
      <circle cx="42" cy="60" r="8" fill="var(--under)" stroke="currentColor" strokeDasharray="3 3" />
    </>
  );
}
