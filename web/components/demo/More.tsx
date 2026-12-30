import Link from "next/link";
import { ArrowRight } from "@/components/icons";

const SIDE = 72;
const line = { fill: "none", stroke: "currentColor", strokeWidth: 1, vectorEffect: "non-scaling-stroke" } as const;

// What else there is to try, each with a small drawing of what it looks like.
const MORE = [
  {
    href: "/demo/engine",
    title: "Fire 500 payments at once",
    text: "Real ones. Make things go wrong while they run, then see whether every cent is still there.",
    drawing: <Rosette />,
  },
  {
    href: "/demo/move",
    title: "Move a shop while it sells",
    text: "Twenty thousand sales change databases with customers at the till. Watch a real run, slowed down where it matters.",
    drawing: <Across />,
  },
  {
    href: "/books",
    title: "Try to change the past",
    text: "Take a payment out of the books, or add a cent to it, and see whose phone notices.",
    drawing: <Seals />,
  },
  {
    href: "/demo/website",
    title: "Buy on a shop’s own website",
    text: "The same checkout, on a page that is not ours.",
    drawing: <Page />,
  },
];

export function More() {
  return (
    <section aria-labelledby="more" className="mt-20 md:mt-28">
      <h2 id="more" className="font-display text-[1.75rem] leading-tight md:text-[2.15rem]">
        Then try to break it
      </h2>
      <ul className="mt-6 grid border-t border-white/12 md:grid-cols-2 md:gap-x-10">
        {MORE.map(({ href, title, text, drawing }) => (
          <li key={href} className="border-b border-white/12">
            <Link href={href} className="group focus-visible:ring-gold/60 flex h-full items-center gap-5 rounded-lg py-6 outline-none focus-visible:ring-[3px]">
              <svg aria-hidden viewBox={`0 0 ${SIDE} ${SIDE}`} className="size-18 shrink-0 text-white/70 transition-colors group-hover:text-white">
                {drawing}
              </svg>
              <span className="min-w-0 flex-1">
                <span className="block text-lg font-medium text-balance">{title}</span>
                <span className="text-vault-muted mt-1 block text-[0.95rem] text-pretty">{text}</span>
              </span>
              <ArrowRight className="size-5 shrink-0 transition-transform group-hover:translate-x-1 motion-reduce:transition-none" />
            </Link>
          </li>
        ))}
      </ul>
    </section>
  );
}

// Everybody pays everybody: twelve seats and the lines between them.
function Rosette() {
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
function Across() {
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
function Seals() {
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

function Page() {
  return (
    <g {...line}>
      <rect x="4" y="10" width="64" height="52" rx="4" />
      <path d="M4 20h64M12 30h26M12 36h20" />
      <rect x="44" y="28" width="16" height="16" rx="1.5" />
      <rect x="12" y="46" width="24" height="9" rx="4.5" fill="currentColor" />
    </g>
  );
}
