import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { SessionEndedNotice, SignInFlow } from "@/components/team/SignInFlow";

export const metadata: Metadata = { title: "Sign in" };

export default function SignInPage() {
  return (
    <>
      <Suspense fallback={null}>
        <SessionEndedNotice />
      </Suspense>
      <SignInFlow title="Welcome back" description="Enter your work email and we'll send you a code. There is no password to remember." />
      <p className="text-vault-muted text-center text-sm">
        New to jwallet?{" "}
        <Link href="/sign-up" className="text-vault-foreground font-medium underline-offset-4 hover:underline">
          Create your business
        </Link>
      </p>
    </>
  );
}
