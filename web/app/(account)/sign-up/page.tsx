import type { Metadata } from "next";
import Link from "next/link";
import { AccountPage } from "@/components/team/AccountPage";
import { SignInFlow } from "@/components/team/SignInFlow";

export const metadata: Metadata = {
  title: "Open your shop",
  description: "Choose what your regulars get and take a first test payment in a few minutes.",
};

export default function SignUpPage() {
  return (
    <AccountPage picture="open-up">
      <SignInFlow
        title="Open your shop"
        description="Name it, choose what your regulars get, and take a first test payment. Start with your work email; we'll send a code to check it's yours."
      />
      <p className="text-muted-foreground mt-7 text-center text-[0.95rem]">
        Already have an account?{" "}
        <Link href="/sign-in" className="text-foreground font-medium underline underline-offset-4">
          Sign in
        </Link>
      </p>
    </AccountPage>
  );
}
