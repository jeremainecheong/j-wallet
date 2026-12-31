import type { Metadata } from "next";
import { PayOnce } from "@/components/start/PayOnce";
import type { TripWire } from "@/lib/demo/trip";
import recorded from "@/lib/demo/tripRecording.json";

export const metadata: Metadata = { title: "Pay once", robots: { index: false } };

export default function PayPage() {
  return <PayOnce recorded={recorded as unknown as TripWire} />;
}
