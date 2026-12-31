import type { Metadata } from "next";
import { Rush } from "@/components/start/Rush";

export const metadata: Metadata = { title: "Pay 500 times at once", robots: { index: false } };

export default function RushPage() {
  return <Rush />;
}
