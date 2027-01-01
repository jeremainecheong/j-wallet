import type { Metadata } from "next";
import { Logo } from "@/components/shell/Logo";
import { SandboxBadge } from "@/components/shell/SandboxBadge";

export const metadata: Metadata = { title: { template: "%s · jwallet for business", default: "jwallet for business" } };

// Signing in, signing up and joining a team: one card on the pale table.
export default function AccountLayout({ children }: { children: React.ReactNode }) {
  return (
    <main className="bg-table relative isolate flex min-h-dvh flex-col items-center px-4 py-8">
      <div className="flex w-full max-w-5xl items-center justify-between">
        <Logo suffix="Business" className="[&>span:first-child]:text-(--logo)" />
        <SandboxBadge />
      </div>
      <div className="rise-in my-auto w-full max-w-md space-y-6 py-10">{children}</div>
    </main>
  );
}
