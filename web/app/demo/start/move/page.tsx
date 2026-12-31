import type { Metadata } from "next";
import { MoveShop } from "@/components/start/MoveShop";

export const metadata: Metadata = { title: "Move the shop", robots: { index: false } };

export default function MovePage() {
  return <MoveShop />;
}
