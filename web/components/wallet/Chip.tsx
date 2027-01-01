import { useId } from "react";

// The metal contact on a payment card. The parent gives it its width.
export function Chip({ className }: { className?: string }) {
  const id = useId();
  return (
    <svg aria-hidden viewBox="0 0 46 36" className={className}>
      <defs>
        <linearGradient id={id} x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#f3efec" />
          <stop offset=".48" stopColor="#b9b0ae" />
          <stop offset=".56" stopColor="#ece7e4" />
          <stop offset="1" stopColor="#c9c1be" />
        </linearGradient>
      </defs>
      <rect width="46" height="36" rx="7" fill={`url(#${id})`} />
      <path d="M0 12H15V24H0M46 12H31V24H46M15 12V0M31 12V0M15 24V36M31 24V36M15 12H31V24H15Z" fill="none" stroke="#6b3444" strokeOpacity=".6" />
    </svg>
  );
}
