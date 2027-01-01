import type { Act } from "@/lib/demo/path";

/** Each of the four things to do has its own block of colour, and --under is that colour for what is drawn on it. */
export const GROUND: Record<Act, string> = {
  pay: "bg-[#8f9d86] text-[#161a17] [--under:#8f9d86]",
  rush: "bg-[#f7e8ae] text-[#161a17] [--under:#f7e8ae]",
  cheat: "bg-[#1f2e4a] text-[#fff] [--under:#1f2e4a]",
  move: "bg-[#c9d9e4] text-[#161a17] [--under:#c9d9e4]",
};
