import type { Metadata } from "next";
import { Logo } from "@/components/shell/Logo";
import { OperatorSignIn } from "@/components/ops/OperatorSignIn";

export const metadata: Metadata = { title: "Sign in · jwallet ops", robots: { index: false } };

export default function OperatorSignInPage() {
  return (
    <main className="bg-vault text-vault-foreground grid min-h-dvh place-items-center px-4 py-12">
      <div className="w-full max-w-md space-y-8">
        <div className="flex justify-center">
          <Logo suffix="Ops" />
        </div>
        <OperatorSignIn />
      </div>
    </main>
  );
}
