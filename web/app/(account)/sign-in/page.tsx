import type { Metadata } from "next";
import Link from "next/link";
import { Soon } from "@/components/shell/Soon";
import { AccountPage } from "@/components/team/AccountPage";
import { SessionEndedNotice, SignInFlow } from "@/components/team/SignInFlow";

export const metadata: Metadata = { title: "Sign in" };

export default function SignInPage() {
  return (
    <AccountPage picture="shopfront">
      <Soon fallback={null}>
        <SessionEndedNotice />
      </Soon>
      <SignInFlow title="Welcome back" description="Enter your work email and we'll send you a code. There is no password to remember." />
      <p className="text-muted-foreground mt-7 text-center text-[0.95rem]">
        New to jwallet?{" "}
        <Link href="/sign-up" className="text-foreground font-medium underline underline-offset-4">
          Open your shop
        </Link>
      </p>
    </AccountPage>
  );
}
