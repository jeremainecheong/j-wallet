import { useId } from "react";

// The metal contact on a payment card. The parent gives it its width.
export function Chip({ className }: { className?: string }) {
  const id = useId();
  return (
    <svg aria-hidden viewBox="0 0 46 36" className={className}>
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#f4f5f3" />
          <stop offset=".48" stopColor="#b4b9b3" />
          <stop offset=".56" stopColor="#eceeeb" />
          <stop offset="1" stopColor="#c3c8c2" />
        </linearGradient>
      </defs>
      <rect width="46" height="36" rx="7" fill={`url(#${id})`} />
      <path d="M0 12H15V24H0M46 12H31V24H46M15 12V0M31 12V0M15 24V36M31 24V36M15 12H31V24H15Z" fill="none" stroke="#4c554d" strokeOpacity=".55" />
    </svg>
  );
}
