"use client";

import { lazily, SheetMissing } from "@/components/app/lazily";
import { ArtIcon } from "@/components/art-icons";
import { Loader2, RefreshCw, ShieldAlert } from "@/components/icons";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { usePayRequest } from "@/app/(buyer)/wallet/IncomingRequests";
import { MoveError } from "@/app/(buyer)/wallet/parts";
import { useBank } from "@/app/(buyer)/wallet/useBank";
import { BigCoin } from "@/components/brand/Coin";
import { SignInCard } from "@/components/buyer/SignInCard";
import { ProfileForm } from "@/components/identity/ProfileForm";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Skeleton } from "@/components/ui/skeleton";
import { DECLINE_REQUEST_MUTATION, REQUEST_QUERY, type DeclineRequestData, type MoneyRequest, type RequestData, type RequestStatus } from "@/graphql/requests";
import { signOut } from "@/lib/buyerSession";
import { graphql } from "@/lib/graphql";
import { sendable } from "@/lib/bank";
import { covers, formatMoney } from "@/lib/money";
import { shortfall } from "@/lib/split";

const TopUpDialog = lazily(() => import("@/app/(buyer)/wallet/TopUpDialog").then((m) => m.TopUpDialog), { missing: SheetMissing });

type Viewer = NonNullable<RequestData["viewer"]>;
type State = { kind: "loading" } | { kind: "failed"; message: string } | { kind: "missing" } | { kind: "ready"; request: MoneyRequest; viewer: Viewer | null };

// Where the link in a request's email leads. Anyone with the link can read and decline it; paying needs the address it
// was sent to.
export function RequestPage({ id }: { id: string }) {
  const [state, setState] = useState<State>({ kind: "loading" });
  const [version, setVersion] = useState(0);
  const reload = useCallback(() => setVersion((v) => v + 1), []);

  useEffect(() => {
    const controller = new AbortController();
    graphql<RequestData, { id: string }>(REQUEST_QUERY, { id }, { signal: controller.signal })
      .then(({ moneyRequest, viewer }) => setState(moneyRequest ? { kind: "ready", request: moneyRequest, viewer } : { kind: "missing" }))
      .catch((error: unknown) => {
        if (!controller.signal.aborted) setState({ kind: "failed", message: error instanceof Error ? error.message : "Something went wrong." });
      });
    return () => controller.abort();
  }, [id, version]);

  if (state.kind === "loading") return <Skeleton className="h-[30rem] rounded-[2rem]" aria-label="Loading request" />;
  if (state.kind === "missing") {
    return (
      <Message title="No such request" body="Check that you opened the whole link from the email.">
        <Button asChild size="lg">
          <Link href="/wallet">Open your wallet</Link>
        </Button>
      </Message>
    );
  }
  if (state.kind === "failed") {
    return (
      <Message title="Could not load this request" body={state.message}>
        <Button size="lg" onClick={reload}>
          <RefreshCw /> Try again
        </Button>
      </Message>
    );
  }
  const { request, viewer } = state;
  return (
    <div className="space-y-4">
      <RequestCard request={request} />
      <Answer request={request} viewer={viewer} onReload={reload} onChange={(next, wallet) => setState({ ...state, request: next, viewer: viewer && wallet ? { ...viewer, wallet } : viewer })} />
    </div>
  );
}

function RequestCard({ request }: { request: MoneyRequest }) {
  const share = request.total.amountMinor !== request.amount.amountMinor;
  return (
    <section className="bg-brand ring-foil sheen rise-in relative isolate overflow-hidden rounded-[2rem] px-6 pt-7 pb-6 text-center text-white" aria-label="Request">
      <BigCoin name={request.requesterEmail.split("@")[0]} className="@container mx-auto size-28" />
      <h1 className="mt-5 text-sm text-white/80">
        <span className="font-medium break-all text-white">{request.requesterEmail}</span> {request.status === "OPEN" ? "asks" : "asked"} you for
      </h1>
      <p className="tabular mt-1 text-5xl big-text:text-[12vw] font-semibold tracking-[-0.03em]" data-testid="request-amount">
        {formatMoney(request.amount)}
      </p>
      {(request.note || request.merchantName) && <p className="mt-3 text-lg font-medium text-balance">{request.note || request.merchantName}</p>}
      <p className="mt-1 text-sm text-white/70">
        {[request.note && request.merchantName && `Paid at ${request.merchantName}`, share && `Your share of ${formatMoney(request.total)}`].filter(Boolean).join(" · ")}
      </p>
      <p className="mt-6 border-t border-white/15 pt-4 text-sm text-white/70">
        <span className="inline-block">Sent to {request.payerHint}</span>
        {request.status === "OPEN" && (
          <span className="block">Open until {new Date(request.expiresAt).toLocaleDateString(undefined, { month: "long", day: "numeric" })}</span>
        )}
      </p>
    </section>
  );
}

const CLOSED: Record<Exclude<RequestStatus, "OPEN">, { title: string; body: string }> = {
  PAID: { title: "Paid", body: "The money is in their wallet. You will find it in your activity." },
  SETTLED: { title: "Already settled", body: "They marked this as paid another way. There is nothing to do." },
  DECLINED: { title: "Declined", body: "They were told that you will not be paying this." },
  CANCELED: { title: "Taken back", body: "They no longer ask for this. There is nothing to do." },
  EXPIRED: { title: "This request ran out", body: "Nobody paid it in time. They can send you a new one." },
};

function Answer({
  request,
  viewer,
  onReload,
  onChange,
}: {
  request: MoneyRequest;
  viewer: Viewer | null;
  onReload: () => void;
  onChange: (request: MoneyRequest, wallet?: Viewer["wallet"]) => void;
}) {
  if (viewer?.id === request.requesterId) {
    return (
      <Message title="You sent this one" body="Your requests show who has paid.">
        <Button asChild size="lg">
          <Link href="/wallet?view=requests">See your requests</Link>
        </Button>
      </Message>
    );
  }
  if (request.status !== "OPEN") {
    const { title, body } = CLOSED[request.status];
    return (
      <Message title={title} body={body} testId="request-closed">
        <Button asChild size="lg" variant="outline">
          <Link href="/wallet">Open your wallet</Link>
        </Button>
      </Message>
    );
  }
  if (!viewer) {
    return (
      <>
        <SignInCard title="Sign in to pay" guest={false} onSignedIn={onReload} />
        <p className="text-muted-foreground px-4 text-center text-sm">
          Use the address the email came to. New here? Signing in opens a free wallet.
        </p>
        <Decline request={request} onChange={onChange} />
      </>
    );
  }
  if (!request.forViewer) {
    return (
      <Message title="This is for someone else" body={`It was sent to ${request.payerHint}, and you are signed in as ${viewer.email ?? "a guest"}.`}>
        <Button
          size="lg"
          onClick={async () => {
            await signOut().catch(() => {});
            onReload();
          }}
        >
          Use another address
        </Button>
      </Message>
    );
  }
  return <Pay request={request} viewer={viewer} onReload={onReload} onChange={onChange} />;
}

function Pay({
  request,
  viewer,
  onReload,
  onChange,
}: {
  request: MoneyRequest;
  viewer: Viewer;
  onReload: () => void;
  onChange: (request: MoneyRequest, wallet?: Viewer["wallet"]) => void;
}) {
  const { busy, error, pay } = usePayRequest((wallet, paid) => onChange(paid, wallet));
  const { state: identity, replace } = useBuyerIdentity();
  const [toppingUp, setToppingUp] = useState(false);
  const { bank } = useBank(true, request.amount.currency, 0);
  // Money still on its way from a bank pays shops, not people.
  const mine = sendable(viewer.wallet.available, bank);
  const short = !covers(mine, request.amount);

  if (identity.kind === "ready" && identity.identity.nextAction === "SUBMIT_PROFILE") {
    return (
      <div className="surface grid gap-4 p-6">
        <div>
          <h2 className="font-display text-2xl">Who is it from?</h2>
          <p className="text-muted-foreground mt-1 text-sm">Add your name once, then you can pay anyone.</p>
        </div>
        <ProfileForm profile={null} submitLabel="Continue" onSaved={replace} />
        <Decline request={request} onChange={onChange} />
      </div>
    );
  }
  return (
    <div className="grid gap-3">
      {!request.known && (
        <Alert variant="warning">
          <ShieldAlert />
          <AlertTitle>You have not paid this person before</AlertTitle>
          <AlertDescription>Only pay if you know them and expected this. A payment cannot be undone.</AlertDescription>
        </Alert>
      )}
      <MoveError message={error} />
      {short ? (
        <Button size="lg" onClick={() => setToppingUp(true)}>
          Top up to pay
        </Button>
      ) : (
        <Button size="lg" className="tabular" disabled={busy || identity.kind === "loading"} onClick={() => void pay(request)}>
          {busy && <Loader2 className="animate-spin" />}
          Pay {formatMoney(request.amount)}
        </Button>
      )}
      <p className="text-muted-foreground text-center text-sm">
        {short ? "You can send" : "From your balance of"} {formatMoney(short ? mine : viewer.wallet.available)}
      </p>
      {error && /limit|verif/i.test(error) && (
        <Button asChild variant="outline" size="lg">
          <Link href="/wallet/verify">See your limits</Link>
        </Button>
      )}
      <Decline request={request} onChange={onChange} disabled={busy} />
      {toppingUp && (
        <TopUpDialog
          buyerId={viewer.id}
          wallet={viewer.wallet}
          bank={null}
          start={{ from: "card", amount: shortfall(mine, request.amount) }}
          onChanged={onReload}
          onDone={(wallet) => {
            onChange(request, wallet);
            onReload();
          }}
          open
          onOpenChange={setToppingUp}
        />
      )}
    </div>
  );
}

function Decline({ request, onChange, disabled = false }: { request: MoneyRequest; onChange: (request: MoneyRequest) => void; disabled?: boolean }) {
  const [open, setOpen] = useState(false);
  const [block, setBlock] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function decline() {
    setBusy(true);
    setError(null);
    try {
      const variables = { input: { id: request.id, block } };
      const { declineMoneyRequest: result } = await graphql<DeclineRequestData, typeof variables>(DECLINE_REQUEST_MUTATION, variables);
      if (!result.request) return setError(result.errors[0]?.message ?? "That did not go through.");
      setOpen(false);
      onChange({ ...request, status: result.request.status });
    } catch (err) {
      setError(err instanceof Error ? err.message : "Something went wrong.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <>
      <Button variant="ghost" size="lg" className="text-muted-foreground w-full" disabled={disabled} onClick={() => setOpen(true)}>
        Decline or block
      </Button>
      <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>Decline this request?</DialogTitle>
            <DialogDescription>They are told that you will not be paying {formatMoney(request.amount)}.</DialogDescription>
          </DialogHeader>
          <label className="bg-foreground/4 flex cursor-pointer items-start gap-3 rounded-2xl p-4 text-sm">
            <Checkbox checked={block} onCheckedChange={(next) => setBlock(next === true)} className="mt-0.5" />
            <span>
              <span className="font-medium">Also block {request.requesterEmail}</span>
              <span className="text-muted-foreground block">You never see or hear about their requests again. They are not told.</span>
            </span>
          </label>
          <MoveError message={error} />
          <DialogFooter>
            <Button variant="outline" disabled={busy} onClick={() => setOpen(false)}>
              Keep it
            </Button>
            <Button variant="destructive" disabled={busy} onClick={() => void decline()}>
              {busy && <Loader2 className="animate-spin" />}
              {block ? "Decline and block" : "Decline"}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </>
  );
}

function Message({ title, body, children, testId }: { title: string; body: string; children: React.ReactNode; testId?: string }) {
  return (
    <div className="surface flex flex-col items-center px-6 py-9 text-center" data-testid={testId} role="status">
      <ArtIcon name="receipt" className="mb-3 size-24" />
      <h2 className="font-display text-2xl">{title}</h2>
      <p className="text-muted-foreground mt-2 mb-6 max-w-xs text-sm text-pretty">{body}</p>
      {children}
    </div>
  );
}
