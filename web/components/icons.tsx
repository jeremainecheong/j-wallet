// jwallet's own icon set, drawn to one set of rules (see web/DESIGN.md, "Icons"):
// - 24 x 24 grid, 2 px padding, so drawing stays inside 2..22.
// - Keylines: circle r9 centred; square 18 x 18; landscape 18 x 14; portrait 14 x 18.
// - One stroke: 2 px, round caps and joins, outline only. Corners radius 2.
// - Straight strokes sit on whole pixels so they render crisp at 24 and 16 px.
// Names stay semantic; sizing works like before (a size-* class or the button's default).
import type { ComponentProps, ReactNode } from "react";

export type IconProps = ComponentProps<"svg"> & { size?: number | string };
export type Icon = ((props: IconProps) => ReactNode) & { displayName?: string };

function icon(name: string, body: ReactNode): Icon {
  const Drawn = ({ size = 24, strokeWidth = 2, ...props }: IconProps) => (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth={strokeWidth}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      focusable="false"
      data-icon={name}
      {...props}
    >
      {body}
    </svg>
  );
  Drawn.displayName = name;
  return Drawn;
}

const shield = "M12 3l8 3v6c0 5-3.4 8.6-8 10-4.6-1.4-8-5-8-10V6z";
const ring = <circle cx="12" cy="12" r="9" />;

// action/*
export const Plus = icon("action/add", <path d="M12 5v14M5 12h14" />);
export const X = icon("action/close", <path d="M6 6l12 12M18 6L6 18" />);
export const XIcon = X;
export const Check = icon("action/confirm", <path d="M5 12l5 5L19 7" />);
export const CheckIcon = Check;
export const Copy = icon(
  "action/copy",
  <>
    <rect x="9" y="9" width="12" height="12" rx="2" />
    <path d="M5 15a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2" />
  </>,
);
export const Save = icon("action/save", <path d="M5 3h11l5 5v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2zM7 3v5h8M7 21v-7h10v7" />);
export const Send = icon("action/send", <path d="M21 3L10 14M21 3l-7 18-4-7-7-4z" />);
export const LogOut = icon("action/sign-out", <path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9" />);
export const ExternalLink = icon(
  "action/open-external",
  <path d="M14 3h7v7M21 3l-9 9M19 14v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h5" />,
);
export const RefreshCw = icon(
  "action/refresh",
  <path d="M3 12a9 9 0 0 1 15.4-6.4L21 8M21 3v5h-5M21 12a9 9 0 0 1-15.4 6.4L3 16M3 21v-5h5" />,
);
export const RotateCcw = icon("action/retry", <path d="M3 12a9 9 0 1 0 2.6-6.4L3 8M3 3v5h5" />);
export const Undo2 = icon("action/undo", <path d="M9 14L4 9l5-5M4 9h11a5 5 0 0 1 0 10h-4" />);
export const MoreHorizontal = icon(
  "action/more",
  <>
    <circle cx="5" cy="12" r="1" />
    <circle cx="12" cy="12" r="1" />
    <circle cx="19" cy="12" r="1" />
  </>,
);

// navigation/*
export const ChevronDownIcon = icon("navigation/chevron-down", <path d="M6 9l6 6 6-6" />);
export const ChevronUpIcon = icon("navigation/chevron-up", <path d="M6 15l6-6 6 6" />);
export const ChevronLeft = icon("navigation/chevron-left", <path d="M15 6l-6 6 6 6" />);
export const ChevronRight = icon("navigation/chevron-right", <path d="M9 6l6 6-6 6" />);
export const ArrowLeft = icon("navigation/back", <path d="M20 12H4M10 6l-6 6 6 6" />);
export const ArrowRight = icon("navigation/forward", <path d="M4 12h16M14 6l6 6-6 6" />);
export const ArrowUpRight = icon("money/sent", <path d="M7 17L17 7M8 7h9v9" />);
export const ArrowDownLeft = icon("money/received", <path d="M17 7L7 17M16 17H7V8" />);
export const TrendingUp = icon("money/growth", <path d="M3 17l6-6 4 4 8-8M15 7h6v6" />);
export const Home = icon("navigation/home", <path d="M3 10l9-7 9 7v9a2 2 0 0 1-2 2h-4v-6H9v6H5a2 2 0 0 1-2-2z" />);
export const Activity = icon("navigation/activity", <path d="M3 12h4l3-7 4 14 3-7h4" />);
export const UserRound = icon(
  "navigation/account",
  <>
    <circle cx="12" cy="8" r="4" />
    <path d="M4 21a8 8 0 0 1 16 0" />
  </>,
);
export const Users = icon(
  "navigation/team",
  <>
    <circle cx="9" cy="8" r="4" />
    <path d="M2 21a7 7 0 0 1 14 0M16 4a4 4 0 0 1 0 8M19 14a7 7 0 0 1 3 7" />
  </>,
);
export const Sliders = icon(
  "navigation/settings",
  <>
    <circle cx="15" cy="7" r="3" />
    <circle cx="9" cy="17" r="3" />
    <path d="M3 7h9M18 7h3M3 17h3M12 17h9" />
  </>,
);
export const LayoutDashboard = icon(
  "navigation/dashboard",
  <>
    <rect x="3" y="3" width="7" height="9" rx="2" />
    <rect x="14" y="3" width="7" height="5" rx="2" />
    <rect x="14" y="12" width="7" height="9" rx="2" />
    <rect x="3" y="16" width="7" height="5" rx="2" />
  </>,
);

// status/*
export const CircleIcon = icon("status/dot", ring);
export const CircleDashed = icon("status/pending", <circle cx="12" cy="12" r="9" pathLength="32" strokeDasharray="2 2" />);
export const Loader2 = icon("status/loading", <path d="M12 3a9 9 0 1 0 9 9" />);
export const AlertCircle = icon(
  "status/error",
  <>
    {ring}
    <path d="M12 7v6M12 17h.01" />
  </>,
);
export const CheckCircle2 = icon(
  "status/success",
  <>
    {ring}
    <path d="M8 12l3 3 5-5" />
  </>,
);
export const BadgeCheck = icon("status/verified", <path d="M12.0 2.5L15.1 4.6L18.7 5.3L19.4 8.9L21.5 12.0L19.4 15.1L18.7 18.7L15.1 19.4L12.0 21.5L8.9 19.4L5.3 18.7L4.6 15.1L2.5 12.0L4.6 8.9L5.3 5.3L8.9 4.6zM9 12l2 2 4-4" />);
export const Clock = icon(
  "status/time",
  <>
    {ring}
    <path d="M12 7v5l3 3" />
  </>,
);
export const ShieldCheck = icon("status/protected", <path d={`${shield}M9 12l2 2 4-4`} />);
export const ShieldAlert = icon("status/at-risk", <path d={`${shield}M12 8v4M12 16h.01`} />);
export const Lock = icon(
  "status/locked",
  <>
    <rect x="5" y="11" width="14" height="10" rx="2" />
    <path d="M8 11V7a4 4 0 0 1 8 0v4M12 15v2" />
  </>,
);
export const Sparkles = icon("status/new", <path d="M10 3l1.9 5.1L17 10l-5.1 1.9L10 17l-1.9-5.1L3 10l5.1-1.9zM19 15v6M16 18h6" />);

// money/*
export const Wallet = icon(
  "money/wallet",
  <path d="M3 8a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2zM21 10h-4a2 2 0 0 0 0 4h4" />,
);
export const CreditCard = icon(
  "money/card",
  <>
    <rect x="3" y="5" width="18" height="14" rx="2" />
    <path d="M3 10h18M7 15h3" />
  </>,
);
export const CircleDollarSign = icon(
  "money/coin",
  <>
    {ring}
    <path d="M15 9.5c-.5-1-1.6-1.5-3-1.5-1.7 0-3 .8-3 2 0 3 6 1.5 6 4.5 0 1.2-1.3 2-3 2-1.4 0-2.5-.5-3-1.5M12 6v2M12 16v2" />
  </>,
);
export const Landmark = icon("money/bank", <path d="M3 9l9-5 9 5M7 11v6M12 11v6M17 11v6M3 21h18" />);
export const ShoppingCart = icon(
  "money/cart",
  <>
    <path d="M3 4h2l2.5 11h11L21 7H6.2" />
    <circle cx="9" cy="20" r="1" />
    <circle cx="17" cy="20" r="1" />
  </>,
);
export const QrCode = icon(
  "money/receive-code",
  <>
    <rect x="3" y="3" width="7" height="7" rx="2" />
    <rect x="14" y="3" width="7" height="7" rx="2" />
    <rect x="3" y="14" width="7" height="7" rx="2" />
    <path d="M14 14h3v3M21 14v1M18 21h3v-3" />
  </>,
);
export const Scale = icon("money/balance", <path d="M12 3v18M7 21h10M5 7h14M5 7l-3 7a3 3 0 0 0 6 0zM19 7l-3 7a3 3 0 0 0 6 0z" />);
export const Gavel = icon(
  "money/dispute",
  <>
    <rect x="9" y="3" width="10" height="6" rx="2" transform="rotate(45 14 6)" />
    <path d="M11 11l-7 7M12 21h8" />
  </>,
);

// objects/*
export const ScanFace = icon(
  "objects/identity",
  <path d="M3 8V5a2 2 0 0 1 2-2h3M16 3h3a2 2 0 0 1 2 2v3M21 16v3a2 2 0 0 1-2 2h-3M8 21H5a2 2 0 0 1-2-2v-3M9 9v1M15 9v1M9 15a4 4 0 0 0 6 0" />,
);
export const Mail = icon(
  "objects/email",
  <>
    <rect x="3" y="5" width="18" height="14" rx="2" />
    <path d="M3 7l9 6 9-6" />
  </>,
);
export const Eye = icon(
  "objects/view",
  <>
    <path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z" />
    <circle cx="12" cy="12" r="3" />
  </>,
);
export const SearchX = icon(
  "objects/not-found",
  <>
    <circle cx="11" cy="11" r="7" />
    <path d="M21 21l-5-5M9 9l4 4M13 9l-4 4" />
  </>,
);
export const Flag = icon("objects/flag", <path d="M5 21V4M5 4c4-2 7 2 12 0v9c-5 2-8-2-12 0" />);
export const FlaskConical = icon("objects/sandbox", <path d="M9 3h6M10 3v6l-5.5 9.5A2 2 0 0 0 6.2 21h11.6a2 2 0 0 0 1.7-2.5L14 9V3M7 15h10" />);
export const BookOpen = icon("objects/ledger", <path d="M12 6C10 4.5 7 4 3 4.5v14c4-.5 7 0 9 1.5 2-1.5 5-2 9-1.5v-14C17 4 14 4.5 12 6zM12 6v14" />);
export const Layers = icon("objects/layers", <path d="M12 3l9 5-9 5-9-5zM3 14l9 5 9-5" />);
export const Key = icon(
  "objects/key",
  <>
    <circle cx="8" cy="16" r="5" />
    <path d="M11.5 12.5L21 3M16 8l3 3" />
  </>,
);
export const Webhook = icon(
  "objects/webhook",
  <>
    <circle cx="12" cy="5" r="2" />
    <circle cx="5" cy="18" r="2" />
    <circle cx="19" cy="18" r="2" />
    <path d="M11 7l-5 9M13 7l5 9M7 18h10" />
  </>,
);
export const Monitor = icon(
  "objects/system-theme",
  <>
    <rect x="3" y="3" width="18" height="13" rx="2" />
    <path d="M8 21h8M12 16v5" />
  </>,
);
export const Sun = icon(
  "objects/light-theme",
  <>
    <circle cx="12" cy="12" r="4" />
    <path d="M12 2v2M12 20v2M2 12h2M20 12h2M5 5l1.5 1.5M17.5 17.5L19 19M5 19l1.5-1.5M17.5 6.5L19 5" />
  </>,
);
export const Moon = icon("objects/dark-theme", <path d="M21 13A9 9 0 1 1 11 3a7 7 0 0 0 10 10z" />);
