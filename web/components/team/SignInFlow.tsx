"use client";

import Link from "next/link";
import { useSearchParams } from "next/navigation";
import { useEffect, useId, useState } from "react";
import { finishSignIn, startSignIn } from "@/app/(account)/actions";
import { ArrowLeft, Loader2, Sparkles } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { OtpInput } from "@/components/ui/otp-input";

const EMAIL = /^[^@\s]+@[^@\s.]+(\.[^@\s.]+)+$/;
const RESEND_AFTER_MS = 30_000;

type CodeStep = { email: string; signInId: string; devCode: string | null; resendAt: number };

// Email, then a six-digit code. The same two steps sign someone in, sign them
// up, and (with invite) add them to the team that invited their address.
export function SignInFlow({
  title,
  description,
  invite,
  submitLabel = "Continue",
}: {
  title: string;
  description: React.ReactNode;
  invite?: { id: string; email: string };
  submitLabel?: string;
}) {
  const [email, setEmail] = useState(invite?.email ?? "");
  const [step, setStep] = useState<CodeStep | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState<"start" | "verify" | null>(null);
  const errorId = useId();

  // Next.js keeps a page it leaves, hidden and with its state. Someone who signs out and comes back starts from the email.
  useEffect(
    () => () => {
      setStep(null);
      setCode("");
      setError(null);
      setBusy(null);
    },
    [],
  );

  async function start(address: string) {
    const normalized = address.trim().toLowerCase();
    if (!EMAIL.test(normalized)) return setError("Enter a valid email address.");
    setBusy("start");
    setError(null);
    try {
      const result = await startSignIn(normalized);
      if (!result.ok) return setError(result.error);
      setCode("");
      setStep({ email: normalized, signInId: result.signInId, devCode: result.devCode, resendAt: Date.now() + RESEND_AFTER_MS });
    } catch {
      setError("We could not send a code. Check your connection and try again.");
    } finally {
      setBusy(null);
    }
  }

  async function verify(value: string) {
    if (!step || busy) return;
    if (value.length !== 6) return setError("Enter the six-digit code.");
    setBusy("verify");
    setError(null);
    try {
      const next = new URLSearchParams(window.location.search).get("next");
      const result = await finishSignIn({ signInId: step.signInId, code: value, inviteId: invite?.id, next });
      // On success the action redirects, and this page stays busy until it goes.
      if (!result || result.ok) return;
      setError(result.error);
      setCode("");
      setBusy(null);
    } catch {
      setError("We could not check the code. Check your connection and try again.");
      setBusy(null);
    }
  }

  const problem = error && (
    <p id={errorId} className="text-destructive text-sm" role="alert">
      {error}
    </p>
  );

  if (step) {
    return (
      <Card>
        <CardHeader>
          <Button
            variant="ghost"
            size="sm"
            className="text-muted-foreground -ml-2 w-fit"
            onClick={() => {
              setStep(null);
              setError(null);
            }}
          >
            <ArrowLeft /> Back
          </Button>
          <CardTitle className="font-display text-3xl">
            <h1>Check your email</h1>
          </CardTitle>
          <CardDescription>
            Enter the code we sent to <span className="text-foreground font-medium break-all">{step.email}</span>.
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          {step.devCode && (
            <div className="bg-muted flex items-center gap-3 rounded-xl p-3 text-sm">
              <Sparkles className="size-4 shrink-0" aria-hidden />
              <span className="flex-1">
                Sandbox: your code is{" "}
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
          <Label htmlFor="team-code" className="sr-only">
            Six-digit code
          </Label>
          <OtpInput
            id="team-code"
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
          {problem}
          <div className="flex items-center justify-between text-sm">
            <span className="text-muted-foreground flex items-center gap-2" aria-live="polite">
              {busy === "verify" && <Loader2 className="size-4 animate-spin" />}
              {busy === "verify" ? "Checking…" : "The code works for 10 minutes."}
            </span>
            <ResendButton resendAt={step.resendAt} busy={busy === "start"} onResend={() => void start(step.email)} />
          </div>
        </CardContent>
      </Card>
    );
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="font-display text-3xl">
          <h1>{title}</h1>
        </CardTitle>
        <CardDescription className="text-pretty">{description}</CardDescription>
      </CardHeader>
      <CardContent>
        <form
          onSubmit={(event) => {
            event.preventDefault();
            void start(email);
          }}
          noValidate
          className="space-y-4"
        >
          <div className="grid gap-2">
            <Label htmlFor="team-email">Work email</Label>
            <Input
              id="team-email"
              type="email"
              inputMode="email"
              autoComplete="email"
              autoFocus={!invite}
              readOnly={Boolean(invite)}
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              placeholder="you@company.com"
              className="read-only:bg-muted h-11"
              aria-invalid={error ? true : undefined}
              aria-describedby={error ? errorId : undefined}
            />
          </div>
          {problem}
          <Button type="submit" size="lg" className="w-full" disabled={busy !== null}>
            {busy === "start" && <Loader2 className="animate-spin" />}
            {busy === "start" ? "Sending code…" : submitLabel}
          </Button>
        </form>
      </CardContent>
    </Card>
  );
}

function ResendButton({ resendAt, busy, onResend }: { resendAt: number; busy: boolean; onResend: () => void }) {
  const [now, setNow] = useState(() => Date.now());
  const waiting = resendAt > now;
  useEffect(() => {
    if (!waiting) return;
    const timer = window.setInterval(() => setNow(Date.now()), 1000);
    return () => window.clearInterval(timer);
  }, [waiting]);
  return (
    <Button variant="link" size="sm" className="h-auto p-0" disabled={waiting || busy} onClick={onResend}>
      {busy ? "Sending…" : waiting ? `Resend in ${Math.ceil((resendAt - now) / 1000)}s` : "Send a new code"}
    </Button>
  );
}

// Why someone who was signed in is looking at sign-in again.
export function SessionEndedNotice() {
  if (useSearchParams().get("ended") !== "1") return null;
  return (
    <p className="rounded-xl border border-white/15 bg-white/5 px-4 py-3 text-center text-sm" role="status">
      You were signed out. Sign in again to carry on.
    </p>
  );
}
