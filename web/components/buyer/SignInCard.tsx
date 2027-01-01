"use client";

import { ArtIcon } from "@/components/art-icons";
import { ArrowLeft, Loader2, ScanFace, Sparkles } from "@/components/icons";
import Link from "next/link";
import { useEffect, useId, useState, useSyncExternalStore } from "react";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { OtpInput } from "@/components/ui/otp-input";
import { Separator } from "@/components/ui/separator";
import {
  START_SIGN_IN_MUTATION,
  VERIFY_SIGN_IN_MUTATION,
  type StartSignInData,
  type StartSignInVariables,
  type VerifySignInData,
  type VerifySignInVariables,
} from "@/graphql/auth";
import {
  DEMO_SIGN_IN_MUTATION,
  type DemoSignInData,
  type DemoSignInVariables,
} from "@/graphql/checkout";
import {
  rememberEmail,
  rememberedEmail,
  markSignedIn,
} from "@/lib/buyerSession";
import { graphql } from "@/lib/graphql";
import { cn } from "@/lib/utils";
import { passkeysWork, signInWithPasskey } from "@/lib/passkeys";

const EMAIL = /^[^@\s]+@[^@\s.]+(\.[^@\s.]+)+$/;
const RESEND_AFTER_MS = 30_000;
const never = () => () => {};

type Step =
  | { kind: "email" }
  | {
      kind: "code";
      email: string;
      signInId: string;
      devCode: string | null;
      resendAt: number;
    };

// Passwordless sign-in: email, then a six-digit code. The first sign-in for
// an address creates the account. The last address used on this device is
// filled in, so a returning buyer only types the code.
export function SignInCard({
  title,
  guest: offerGuest = true,
  plain = false,
  onSignedIn,
}: {
  title: string;
  // Beside something else on a white page: no card around it.
  plain?: boolean;
  // Off where only an account with an email will do.
  guest?: boolean;
  onSignedIn: () => void;
}) {
  const [step, setStep] = useState<Step>({ kind: "email" });
  const [email, setEmail] = useState(() => rememberedEmail());
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState<"start" | "verify" | "guest" | "passkey" | null>(null);
  const errorId = useId();
  const passkeys = useSyncExternalStore(never, passkeysWork, () => false);

  // What was behind the sign-in starts from its top, wherever the keyboard had scrolled the page to.
  function arrive() {
    window.scrollTo({ top: 0 });
    onSignedIn();
  }

  async function start(address: string) {
    const normalized = address.trim().toLowerCase();
    if (!EMAIL.test(normalized)) {
      setError("Enter a valid email address.");
      return;
    }
    setBusy("start");
    setError(null);
    try {
      const { startSignIn } = await graphql<
        StartSignInData,
        StartSignInVariables
      >(START_SIGN_IN_MUTATION, {
        input: { email: normalized },
      });
      if (startSignIn.errors.length > 0 || !startSignIn.signInId) {
        setError(startSignIn.errors[0]?.message ?? "Could not send a code.");
        return;
      }
      setCode("");
      setStep({
        kind: "code",
        email: normalized,
        signInId: startSignIn.signInId,
        devCode: startSignIn.devCode,
        resendAt: Date.now() + RESEND_AFTER_MS,
      });
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not send a code.");
    } finally {
      setBusy(null);
    }
  }

  async function verify(value: string) {
    if (step.kind !== "code" || busy) return;
    if (value.length !== 6) {
      setError("Enter the six-digit code.");
      return;
    }
    setBusy("verify");
    setError(null);
    try {
      const { verifySignIn } = await graphql<
        VerifySignInData,
        VerifySignInVariables
      >(VERIFY_SIGN_IN_MUTATION, {
        input: { signInId: step.signInId, code: value },
      });
      if (!verifySignIn.token) {
        const first = verifySignIn.errors[0];
        setError(first?.message ?? "Could not sign in.");
        setCode("");
        if (first?.code === "CODE_EXPIRED") setStep({ ...step, resendAt: 0 });
        setBusy(null);
        return;
      }
      markSignedIn();
      rememberEmail(step.email);
      arrive();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not sign in.");
      setBusy(null);
    }
  }

  async function passkey() {
    setBusy("passkey");
    setError(null);
    try {
      const outcome = await signInWithPasskey();
      if (outcome.kind === "done") {
        markSignedIn({ locks: true });
        return arrive();
      }
      if (outcome.kind === "refused") setError(outcome.message);
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not sign in.");
    }
    setBusy(null);
  }

  async function guest() {
    setBusy("guest");
    setError(null);
    try {
      await graphql<DemoSignInData, DemoSignInVariables>(
        DEMO_SIGN_IN_MUTATION,
        { input: {} },
      );
      markSignedIn();
      arrive();
    } catch (err) {
      setError(err instanceof Error ? err.message : "Could not sign in.");
      setBusy(null);
    }
  }

  if (step.kind === "code") {
    return (
      <Card className={cn("rounded-[1.75rem] border-0", plain && "bg-transparent py-0 shadow-none *:px-0")}>
        <CardHeader>
          <Button
            variant="ghost"
            size="sm"
            className="text-muted-foreground -ml-2 w-fit"
            onClick={() => {
              setStep({ kind: "email" });
              setError(null);
            }}
          >
            <ArrowLeft /> Use another email
          </Button>
          {/* A page that gives the form its own room has a picture already. */}
          {!plain && <ArtIcon name="envelope" className="mx-auto mb-1" />}
          <CardTitle className="font-display text-2xl">
            <h2>Check your email</h2>
          </CardTitle>
          <CardDescription>
            Enter the code we sent to{" "}
            <span className="text-foreground font-medium">{step.email}</span>.
            If you are new, your jwallet account is created when you sign in.
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          {step.devCode && (
            <div className="bg-accent flex items-center gap-3 rounded-[1.25rem] p-3 pl-4 text-sm">
              <Sparkles className="size-4 shrink-0" aria-hidden />
              <span className="flex-1">
                Demo code{" "}
                <span className="tabular font-semibold" data-testid="dev-code">
                  {step.devCode}
                </span>
                .{" "}
                <Link
                  href={`/inbox?to=${encodeURIComponent(step.email)}`}
                  target="_blank"
                  className="font-medium underline underline-offset-4"
                >
                  See the email
                </Link>
              </span>
              <Button
                size="sm"
                variant="outline"
                disabled={busy !== null}
                onClick={() => {
                  setCode(step.devCode!);
                  void verify(step.devCode!);
                }}
              >
                Fill in
              </Button>
            </div>
          )}
          <Label htmlFor="sign-in-code" className="sr-only">
            Six-digit code
          </Label>
          <OtpInput
            id="sign-in-code"
            value={code}
            onChange={(value) => {
              setCode(value);
              if (error) setError(null);
            }}
            onComplete={(value) => void verify(value)}
            disabled={busy === "verify"}
            invalid={Boolean(error)}
            autoFocus
            aria-describedby={error ? errorId : undefined}
          />
          {error && (
            <p id={errorId} className="text-destructive text-sm" role="alert">
              {error}
            </p>
          )}
          <div className="flex items-center justify-between text-sm">
            <span className="text-muted-foreground flex items-center gap-2">
              {busy === "verify" && <Loader2 className="size-4 animate-spin" />}
              {busy === "verify"
                ? "Checking…"
                : "The code works for 10 minutes."}
            </span>
            <ResendButton
              resendAt={step.resendAt}
              busy={busy === "start"}
              onResend={() => void start(step.email)}
            />
          </div>
        </CardContent>
      </Card>
    );
  }

  return (
    <Card className={cn("rounded-[1.75rem] border-0", plain && "bg-transparent py-0 shadow-none *:px-0")}>
      <CardHeader>
        <CardTitle className="font-display text-2xl">
          <h2>{title}</h2>
        </CardTitle>
        <CardDescription>
          Use your email. We&apos;ll send a one-time code, so there&apos;s no
          password to remember.
        </CardDescription>
      </CardHeader>
      <CardContent>
        <form
          onSubmit={(event) => {
            event.preventDefault();
            void start(email);
          }}
          noValidate
          className="space-y-3"
        >
          <Label htmlFor="sign-in-email">Email</Label>
          <Input
            id="sign-in-email"
            type="email"
            inputMode="email"
            autoComplete="email"
            autoFocus
            value={email}
            onChange={(event) => setEmail(event.target.value)}
            placeholder="you@example.com"
            className="h-11"
            aria-invalid={error ? true : undefined}
            aria-describedby={error ? errorId : undefined}
          />
          {error && (
            <p id={errorId} className="text-destructive text-sm" role="alert">
              {error}
            </p>
          )}
          <Button
            type="submit"
            size="lg"
            className="w-full"
            disabled={busy !== null}
          >
            {busy === "start" && <Loader2 className="animate-spin" />}
            {busy === "start" ? "Sending code…" : "Continue"}
          </Button>
        </form>
        {passkeys && (
          <Button variant="ghost" size="lg" className="mt-2 w-full" disabled={busy !== null} onClick={() => void passkey()}>
            {busy === "passkey" ? <Loader2 className="animate-spin" /> : <ScanFace />}
            Use a passkey
          </Button>
        )}
        {offerGuest && (<>
        <div className="my-4 flex items-center gap-3">
          <Separator className="flex-1" />
          <span className="text-muted-foreground text-xs">or</span>
          <Separator className="flex-1" />
        </div>
        <Button
          variant="outline"
          size="lg"
          className="w-full"
          disabled={busy !== null}
          onClick={() => void guest()}
        >
          {busy === "guest" && <Loader2 className="animate-spin" />}
          Try it as a sandbox guest
        </Button>
        </>)}
      </CardContent>
    </Card>
  );
}

function ResendButton({
  resendAt,
  busy,
  onResend,
}: {
  resendAt: number;
  busy: boolean;
  onResend: () => void;
}) {
  const [now, setNow] = useState(() => Date.now());
  const waiting = resendAt > now;
  useEffect(() => {
    if (!waiting) return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [waiting]);

  return (
    <Button
      variant="link"
      size="sm"
      className="h-auto p-0"
      disabled={waiting || busy}
      onClick={onResend}
    >
      {busy
        ? "Sending…"
        : waiting
          ? `Resend in ${Math.ceil((resendAt - now) / 1000)}s`
          : "Send a new code"}
    </Button>
  );
}
