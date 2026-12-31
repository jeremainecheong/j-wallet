import type { Metadata } from "next";
import { Cheat } from "@/components/start/Cheat";

export const metadata: Metadata = { title: "Try to cheat", robots: { index: false } };

export default function CheatPage() {
  return <Cheat />;
}
