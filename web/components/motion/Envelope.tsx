// A paper envelope in three layers, for something to stand in: the back, whatever is in it, the front, and the flap, which is
// over all of them while it is shut and behind them once it is open. What moves them is in app/motion.css. Paper is white in
// either theme.
const SHEET = "absolute inset-0 size-full overflow-visible";

export const EnvelopeBack = ({ className }: { className?: string }) => (
  <svg viewBox="0 0 300 190" preserveAspectRatio="none" aria-hidden className={`${SHEET} ${className ?? ""}`}>
    <rect width="300" height="190" rx="9" fill="#c8d0c4" />
    <path d="M0 9a9 9 0 0 1 9-9h282a9 9 0 0 1 9 9v60H0z" fill="#b3bdae" />
  </svg>
);

export const EnvelopeFront = ({ className }: { className?: string }) => (
  <svg viewBox="0 0 300 190" preserveAspectRatio="none" aria-hidden className={`${SHEET} ${className ?? ""}`}>
    <path d="M0 4 148 104a4 4 0 0 1 0 6L4 188a9 9 0 0 1-4-7z" fill="#e4e9e0" />
    <path d="M300 4 152 104a4 4 0 0 0 0 6l144 78a9 9 0 0 0 4-7z" fill="#dfe5db" />
    <path d="M3 186 136 92q14-9 28 0l133 94a9 9 0 0 1-6 4H9a9 9 0 0 1-6-4z" fill="#161a1714" transform="translate(0 -2)" />
    <path d="M3 187 136 94q14-9 28 0l133 93a9 9 0 0 1-6 3H9a9 9 0 0 1-6-3z" fill="#f2f5ef" />
  </svg>
);

/** lining: the colour inside. seal: what holds it shut. */
export const EnvelopeFlap = ({ lining, seal, className }: { lining: string; seal?: React.ReactNode; className?: string }) => (
  <span aria-hidden className={`absolute inset-x-0 top-0 block h-[62%] origin-top transform-3d ${className ?? ""}`}>
    <svg viewBox="0 0 300 118" preserveAspectRatio="none" className={`${SHEET} drop-shadow-[0_3px_3px_#161a1733] backface-hidden`}>
      <path d="M9 0h282a9 9 0 0 1 6 15L164 112q-14 9-28 0L3 15A9 9 0 0 1 9 0z" fill="#f8faf6" />
      <path d="M3 15l133 97q14 9 28 0l133-97" fill="none" stroke="#161a1714" strokeWidth="1.2" />
    </svg>
    {/* The inside: turned over, and drawn upside down for that. */}
    <svg viewBox="0 0 300 118" preserveAspectRatio="none" className={`${SHEET} rotate-x-180 backface-hidden`}>
      <path d="M9 0h282a9 9 0 0 1 6 15L164 112q-14 9-28 0L3 15A9 9 0 0 1 9 0z" fill="#f2f5ef" transform="translate(0 118) scale(1 -1)" />
      <path d="M18 5h264L160 103q-10 6-20 0z" fill={lining} transform="translate(0 118) scale(1 -1)" />
    </svg>
    {seal && <span className="absolute bottom-0 left-1/2 block -translate-x-1/2 translate-y-[30%] drop-shadow-[0_3px_4px_#161a1740] backface-hidden">{seal}</span>}
  </span>
);
