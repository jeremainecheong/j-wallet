import type { Metadata } from "next";

export const metadata: Metadata = { title: { template: "%s · jwallet for business", default: "jwallet for business" } };

// Its pages are laid out by AccountPage, each with its own photograph.
export default function AccountLayout({ children }: { children: React.ReactNode }) {
  return children;
}
