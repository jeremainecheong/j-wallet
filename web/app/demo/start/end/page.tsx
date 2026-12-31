import type { Metadata } from "next";
import { End } from "@/components/start/End";

export const metadata: Metadata = { title: "The end", robots: { index: false } };

export default function EndPage() {
  return <End />;
}
