import type { Metadata } from "next";
import Link from "next/link";
import { SignInFlow } from "@/components/team/SignInFlow";

export const metadata: Metadata = {
  title: "Create your business",
  description: "Open a jwallet business account and take your first test payment in a few minutes.",
};

export default function SignUpPage() {
  return (
    <>
      <SignInFlow
        title="Create your business"
        description="Take your first test payment in a few minutes. Start with your work email; we'll send a code to check it's yours."
      />
      <p className="text-vault-muted text-center text-sm">
        Already have an account?{" "}
        <Link href="/sign-in" className="text-vault-foreground font-medium underline-offset-4 hover:underline">
          Sign in
        </Link>
      </p>
    </>
  );
}
