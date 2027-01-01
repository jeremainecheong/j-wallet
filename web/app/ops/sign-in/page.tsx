import type { Metadata } from "next";
import { Afresh } from "@/components/shell/Afresh";
import { Logo } from "@/components/shell/Logo";
import { OperatorSignIn } from "@/components/ops/OperatorSignIn";

export const metadata: Metadata = { title: "Sign in · jwallet staff", robots: { index: false } };

// Plain and without a picture, so that nobody takes it for the page where shops sign in.
export default function OperatorSignInPage() {
  return (
    <main className="border-[#8f9d86] flex min-h-dvh flex-col border-t-4 px-5 py-4 md:px-8 md:py-6">
      <Logo suffix="Staff" className="w-fit [&>span:first-child]:text-(--logo)" />
      <div className="mx-auto w-full max-w-[25rem] pt-10 pb-12 md:my-auto">
        <Afresh>
          <OperatorSignIn />
        </Afresh>
      </div>
    </main>
  );
}
