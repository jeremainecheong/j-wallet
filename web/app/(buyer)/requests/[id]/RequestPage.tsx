"use client";

import { lazily, SheetMissing } from "@/components/app/lazily";
import { ArtIcon } from "@/components/art-icons";
import { Check, Loader2, RefreshCw, ShieldAlert } from "@/components/icons";
import Link from "next/link";
import { useCallback, useEffect, useState } from "react";
import { usePayRequest } from "@/app/(buyer)/wallet/IncomingRequests";
import { MoveError } from "@/app/(buyer)/wallet/parts";
import { useBank } from "@/app/(buyer)/wallet/useBank";
import { PAID_TICK } from "@/app/(buyer)/checkout/[orderId]/parts";
import { Coin } from "@/components/brand/Coin";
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
import { cn } from "@/lib/utils";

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

  if (state.kind === "loading") return <Skeleton className="h-[30rem] rounded-[1.75rem]" aria-label="Loading request" />;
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
    <div className="space-y-6">
      <RequestCard request={request} />
      <Answer request={request} viewer={viewer} onReload={reload} onChange={(next, wallet) => setState({ ...state, request: next, viewer: viewer && wallet ? { ...viewer, wallet } : viewer })} />
    </div>
  );
}

function RequestCard({ request }: { request: MoneyRequest }) {
  const share = request.total.amountMinor !== request.amount.amountMinor;
  return (
    <section className="bg-vault rise-in rounded-[1.75rem] px-6 pt-9 pb-8 text-center md:px-12 md:pt-12" aria-label="Request">
      <Coin name={request.requesterEmail} className="mx-auto size-18 text-4xl" />
      <h1 className="mt-5 text-lg text-balance">
        <span className="font-semibold wrap-anywhere">{request.requesterEmail}</span> {request.status === "OPEN" ? "asks" : "asked"} you for
      </h1>
      <p className={cn("tabular mt-2 leading-none font-[650] tracking-[-0.045em] big-text:text-[13vw]", formatMoney(request.amount).length > 7 ? "text-[3.5rem] md:text-[4.5rem]" : "text-[4.25rem] md:text-[5.25rem]")} data-testid="request-amount">
        {formatMoney(request.amount)}
      </p>
      {(request.note || request.merchantName) && <p className="font-display mt-5 text-[1.5rem] leading-tight text-balance break-words">{request.note || request.merchantName}</p>}
      <p className="text-vault-muted mt-2">
        {[request.note && request.merchantName && `Paid at ${request.merchantName}`, share && `Your share of ${formatMoney(request.total)}`].filter(Boolean).join(" · ")}
      </p>
      <p className="text-vault-muted mt-4">
        <span className="inline-block">Sent to {request.payerHint}.</span>{" "}
        {request.status === "OPEN" && <span className="inline-block">Open until {new Date(request.expiresAt).toLocaleDateString(undefined, { month: "long", day: "numeric" })}.</span>}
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
      <Message title={title} body={body} testId="request-closed" paid={request.status === "PAID"}>
        <Button asChild size="lg" variant="outline">
          <Link href="/wallet">Open your wallet</Link>
        </Button>
      </Message>
    );
  }
  if (!viewer) {
    return (
      <>
        <SignInCard plain title="Sign in to pay" guest={false} onSignedIn={onReload} />
        <p className="text-muted-foreground text-pretty">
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
      <div className="grid gap-5">
        <div>
          <h2 className="font-display text-[2rem] leading-tight">Who is it from?</h2>
          <p className="text-muted-foreground mt-2">Add your name once, then you can pay anyone.</p>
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
        <Button size="xl" onClick={() => setToppingUp(true)}>
          Top up to pay
        </Button>
      ) : (
        <Button size="xl" className="tabular" disabled={busy || identity.kind === "loading"} onClick={() => void pay(request)}>
          {busy && <Loader2 className="animate-spin" />}
          Pay {formatMoney(request.amount)}
        </Button>
      )}
      <p className="text-muted-foreground text-center">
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
      <Button variant="outline" size="xl" className="w-full" disabled={disabled} onClick={() => setOpen(true)}>
        Decline or block
      </Button>
      <Dialog open={open} onOpenChange={(next) => !busy && setOpen(next)}>
        <DialogContent className="sm:max-w-sm">
          <DialogHeader>
            <DialogTitle>Decline this request?</DialogTitle>
            <DialogDescription>They are told that you will not be paying {formatMoney(request.amount)}.</DialogDescription>
          </DialogHeader>
          <label className="bg-vault flex cursor-pointer items-start gap-3 rounded-[0.875rem] p-4">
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

function Message({ title, body, children, testId, paid = false }: { title: string; body: string; children: React.ReactNode; testId?: string; paid?: boolean }) {
  return (
    <div className="flex flex-col items-center px-4 py-6 text-center" data-testid={testId} role="status">
      {paid ? (
        <span aria-hidden className={cn(PAID_TICK, "mb-5")}>
          <Check />
        </span>
      ) : (
        <ArtIcon name="envelope" className="mb-4" />
      )}
      <h2 className="font-display text-[2rem] leading-tight text-balance">{title}</h2>
      <p className="text-muted-foreground mt-2.5 mb-7 max-w-sm text-lg text-pretty">{body}</p>
      {children}
    </div>
  );
}
