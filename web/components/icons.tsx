// jwallet's own icon set, drawn like banknote engraving (see web/DESIGN.md, "Icons"):
// - 24 x 24 grid, filled outlines, no strokes: every line has a thin side and a heavy side.
// - Bodies are lit from the top left. Open strokes follow a slanted nib, as in the display serif.
// - The outlines live in icon-paths.ts, built from the drawings in web/design/icons. Do not edit them by hand.
// Names stay semantic; size with a size-* class, the size prop or the button's default. For the large
// engraved drawings see art-icons.tsx.
import type { ComponentProps, ReactNode } from "react";
import * as paths from "./icon-paths";

export type IconProps = ComponentProps<"svg"> & { size?: number | string };
export type Icon = ((props: IconProps) => ReactNode) & { displayName?: string };

function icon(name: string, d: string): Icon {
  const Drawn = ({ size = 24, ...props }: IconProps) => (
    <svg
      xmlns="http://www.w3.org/2000/svg"
      width={size}
      height={size}
      viewBox="0 0 24 24"
      fill="currentColor"
      aria-hidden="true"
      focusable="false"
      data-icon={name}
      {...props}
    >
      <path d={d} />
    </svg>
  );
  Drawn.displayName = name;
  return Drawn;
}

// action/*
export const Plus = /* @__PURE__ */ icon("action/add", paths.Plus);
export const Minus = /* @__PURE__ */ icon("action/remove-one", paths.Minus);
export const Backspace = /* @__PURE__ */ icon("action/delete-digit", paths.Backspace);
export const Play = /* @__PURE__ */ icon("media/play", paths.Play);
export const Pause = /* @__PURE__ */ icon("media/pause", paths.Pause);
export const Sound = /* @__PURE__ */ icon("media/volume-notice", paths.Sound);
export const SoundOff = /* @__PURE__ */ icon("media/volume-mute", paths.SoundOff);
export const X = /* @__PURE__ */ icon("action/close", paths.X);
export const XIcon = X;
export const Check = /* @__PURE__ */ icon("action/confirm", paths.Check);
export const CheckIcon = Check;
export const Copy = /* @__PURE__ */ icon("action/copy", paths.Copy);
export const Save = /* @__PURE__ */ icon("action/save", paths.Save);
export const Send = /* @__PURE__ */ icon("action/send", paths.Send);
export const LogOut = /* @__PURE__ */ icon("action/sign-out", paths.LogOut);
export const ExternalLink = /* @__PURE__ */ icon("action/open-external", paths.ExternalLink);
export const RefreshCw = /* @__PURE__ */ icon("action/refresh", paths.RefreshCw);
export const RotateCcw = /* @__PURE__ */ icon("action/retry", paths.RotateCcw);
export const Undo2 = /* @__PURE__ */ icon("action/undo", paths.Undo2);
export const MoreHorizontal = /* @__PURE__ */ icon("action/more", paths.MoreHorizontal);

// navigation/*
export const ChevronDownIcon = /* @__PURE__ */ icon("navigation/chevron-down", paths.ChevronDownIcon);
export const ChevronUpIcon = /* @__PURE__ */ icon("navigation/chevron-up", paths.ChevronUpIcon);
export const ChevronLeft = /* @__PURE__ */ icon("navigation/chevron-left", paths.ChevronLeft);
export const ChevronRight = /* @__PURE__ */ icon("navigation/chevron-right", paths.ChevronRight);
export const ArrowLeft = /* @__PURE__ */ icon("navigation/back", paths.ArrowLeft);
export const ArrowRight = /* @__PURE__ */ icon("navigation/forward", paths.ArrowRight);
export const Home = /* @__PURE__ */ icon("navigation/home", paths.Home);
export const Activity = /* @__PURE__ */ icon("navigation/activity", paths.Activity);
export const UserRound = /* @__PURE__ */ icon("navigation/account", paths.UserRound);
export const LayoutDashboard = /* @__PURE__ */ icon("navigation/dashboard", paths.LayoutDashboard);

// money/*
export const ArrowUpRight = /* @__PURE__ */ icon("money/sent", paths.ArrowUpRight);
export const ArrowDownLeft = /* @__PURE__ */ icon("money/received", paths.ArrowDownLeft);
export const TrendingUp = /* @__PURE__ */ icon("money/growth", paths.TrendingUp);
export const Wallet = /* @__PURE__ */ icon("money/wallet", paths.Wallet);
export const CreditCard = /* @__PURE__ */ icon("money/card", paths.CreditCard);
export const CircleDollarSign = /* @__PURE__ */ icon("money/coin", paths.CircleDollarSign);
export const Landmark = /* @__PURE__ */ icon("money/bank", paths.Landmark);
export const ShoppingCart = /* @__PURE__ */ icon("money/cart", paths.ShoppingCart);
export const QrCode = /* @__PURE__ */ icon("money/receive-code", paths.QrCode);
export const Scale = /* @__PURE__ */ icon("money/balance", paths.Scale);
export const Gavel = /* @__PURE__ */ icon("money/dispute", paths.Gavel);

// status/*
export const CircleIcon = /* @__PURE__ */ icon("status/dot", paths.CircleIcon);
export const CircleDashed = /* @__PURE__ */ icon("status/pending", paths.CircleDashed);
export const Loader2 = /* @__PURE__ */ icon("status/loading", paths.Loader2);
export const AlertCircle = /* @__PURE__ */ icon("status/error", paths.AlertCircle);
export const CheckCircle2 = /* @__PURE__ */ icon("status/success", paths.CheckCircle2);
export const BadgeCheck = /* @__PURE__ */ icon("status/verified", paths.BadgeCheck);
export const Clock = /* @__PURE__ */ icon("status/time", paths.Clock);
export const ShieldCheck = /* @__PURE__ */ icon("status/protected", paths.ShieldCheck);
export const ShieldAlert = /* @__PURE__ */ icon("status/at-risk", paths.ShieldAlert);
export const Lock = /* @__PURE__ */ icon("status/locked", paths.Lock);
export const Sparkles = /* @__PURE__ */ icon("status/new", paths.Sparkles);

// objects/*
export const ScanFace = /* @__PURE__ */ icon("objects/identity", paths.ScanFace);
export const Mail = /* @__PURE__ */ icon("objects/email", paths.Mail);
export const Eye = /* @__PURE__ */ icon("objects/view", paths.Eye);
export const SearchX = /* @__PURE__ */ icon("objects/not-found", paths.SearchX);
export const Flag = /* @__PURE__ */ icon("objects/flag", paths.Flag);
export const FlaskConical = /* @__PURE__ */ icon("objects/sandbox", paths.FlaskConical);
export const BookOpen = /* @__PURE__ */ icon("objects/ledger", paths.BookOpen);
export const Layers = /* @__PURE__ */ icon("objects/layers", paths.Layers);
export const Webhook = /* @__PURE__ */ icon("objects/webhook", paths.Webhook);
export const Monitor = /* @__PURE__ */ icon("objects/system-theme", paths.Monitor);
export const Sun = /* @__PURE__ */ icon("objects/light-theme", paths.Sun);
export const Moon = /* @__PURE__ */ icon("objects/dark-theme", paths.Moon);

// search, teams, billing, alerts
export const Search = /* @__PURE__ */ icon("action/search", paths.Search);
export const Filter = /* @__PURE__ */ icon("action/filter", paths.Filter);
export const Download = /* @__PURE__ */ icon("action/download", paths.Download);
export const Trash = /* @__PURE__ */ icon("action/delete", paths.Trash);
export const Repeat = /* @__PURE__ */ icon("action/repeat", paths.Repeat);
export const Settings = /* @__PURE__ */ icon("navigation/settings", paths.Settings);
export const Users = /* @__PURE__ */ icon("navigation/team", paths.Users);
export const Bell = /* @__PURE__ */ icon("status/alerts", paths.Bell);
export const Receipt = /* @__PURE__ */ icon("money/receipt", paths.Receipt);
export const Invoice = /* @__PURE__ */ icon("money/invoice", paths.Invoice);
export const Award = /* @__PURE__ */ icon("money/reward", paths.Award);
export const Tag = /* @__PURE__ */ icon("money/code", paths.Tag);
export const Switches = /* @__PURE__ */ icon("objects/switches", paths.Switches);
export const Gift = /* @__PURE__ */ icon("money/gift", paths.Gift);
export const Browser = /* @__PURE__ */ icon("objects/website", paths.Browser);
export const Store = /* @__PURE__ */ icon("money/shop", paths.Store);
export const MapPin = /* @__PURE__ */ icon("objects/place", paths.MapPin);
export const IdBadge = /* @__PURE__ */ icon("objects/id-badge", paths.IdBadge);
export const Key = /* @__PURE__ */ icon("objects/key", paths.Key);
export const Calendar = /* @__PURE__ */ icon("objects/calendar", paths.Calendar);
export const Contacts = /* @__PURE__ */ icon("objects/customers", paths.Contacts);

// the app on a phone
export const Scan = /* @__PURE__ */ icon("action/scan", paths.Scan);
export const Phone = /* @__PURE__ */ icon("objects/phone", paths.Phone);
export const Share = /* @__PURE__ */ icon("action/share", paths.Share);
