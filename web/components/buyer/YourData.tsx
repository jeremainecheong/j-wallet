"use client";

import Link from "next/link";
import { useEffect, useId, useState } from "react";
import { toast } from "sonner";
import { ChevronRight, Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Label } from "@/components/ui/label";
import { OtpInput } from "@/components/ui/otp-input";
import { Skeleton } from "@/components/ui/skeleton";
import {
  CANCEL_ACCOUNT_DELETION,
  type CancelAccountDeletion,
  type Confirmation,
  DOWNLOAD_PERSONAL_DATA,
  type DownloadPersonalData,
  PERSONAL_DATA_QUERY,
  type PersonalData,
  type PersonalDataAction,
  type PersonalDataQuery,
  SCHEDULE_ACCOUNT_DELETION,
  type ScheduleAccountDeletion,
  START_PERSONAL_DATA_ACTION,
  type StartPersonalDataAction,
} from "@/graphql/personalData";
import { blocker } from "@/lib/blockers";
import { graphql } from "@/lib/graphql";

const FAILED = "We did not hear back. Check your connection and try again.";
const day = (iso: string) => new Date(iso).toLocaleDateString(undefined, { day: "numeric", month: "long", year: "numeric" });

// Taking a copy of everything we hold, and leaving.
export function YourData() {
  const [data, setData] = useState<{ email: string | null; standing: PersonalData } | "loading" | "failed">("loading");
  const [asking, setAsking] = useState<PersonalDataAction | null>(null);

  useEffect(() => {
    const controller = new AbortController();
    graphql<PersonalDataQuery>(PERSONAL_DATA_QUERY, {}, { signal: controller.signal })
      .then(({ viewer }) =>
        setData({ email: viewer?.email ?? null, standing: viewer?.personalData ?? { deleteAt: null, blockers: [] } }),
      )
      .catch(() => {
        if (!controller.signal.aborted) setData("failed");
      });
    return () => controller.abort();
  }, []);

  if (data === "failed")
    return <p className="surface text-muted-foreground py-4">This did not load. Reload the page to try again.</p>;
  if (data === "loading") return <Skeleton className="h-28 rounded-[1.25rem]" />;
  const { email, standing } = data;
  const keep = (next: PersonalData) => setData({ email, standing: next });
  return (
    <div className="space-y-3">
      {standing.deleteAt && <Leaving at={standing.deleteAt} blockers={standing.blockers} onKept={keep} />}
      <div className="surface divide-y">
        <Row title="Download your data" text="Everything we hold about you, in one file." onClick={() => setAsking("DOWNLOAD")} />
        {!standing.deleteAt && (
          <Row
            title="Delete your account"
            text="Two weeks to change your mind."
            destructive
            onClick={() => setAsking("DELETE")}
          />
        )}
      </div>
      <p className="text-muted-foreground border-t pt-4 text-sm">
        <Link href="/privacy" className="underline underline-offset-4">
          What we keep, and for how long
        </Link>
      </p>
      <Dialog open={asking !== null} onOpenChange={(open) => !open && setAsking(null)}>
        <DialogContent className="sm:max-w-md">
          {asking === "DOWNLOAD" && (
            <Confirm action="DOWNLOAD" email={email} onDone={() => setAsking(null)} title="Download your data">
              Your details, payments, transfers, cards, emails and messages with us, as a file that other programs can read. Keep
              it somewhere safe.
            </Confirm>
          )}
          {asking === "DELETE" &&
            (standing.blockers.length > 0 ? (
              <NotYet blockers={standing.blockers} />
            ) : (
              <Confirm
                action="DELETE"
                email={email}
                title="Delete your account"
                onDone={(next) => {
                  if (next) keep(next);
                  setAsking(null);
                }}
              >
                In two weeks we delete your name, address, cards, banks, rewards and messages. Until then you can change your mind
                here. Records of your payments stay, without your name on them. Gift cards and prepaid money you
                have not used at a shop are lost, so spend those first.
              </Confirm>
            ))}
        </DialogContent>
      </Dialog>
    </div>
  );
}

function Row({ title, text, destructive, onClick }: { title: string; text: string; destructive?: boolean; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="pressable focus-visible:ring-ring/50 flex w-full items-center gap-4 py-4 text-left outline-none focus-visible:rounded-xl focus-visible:ring-[3px]"
    >
      <span className="min-w-0 flex-1">
        <span className={`block text-[0.95rem] font-medium ${destructive ? "text-destructive" : ""}`}>{title}</span>
        <span className="text-muted-foreground block text-sm">{text}</span>
      </span>
      <ChevronRight className="text-muted-foreground size-4 shrink-0" aria-hidden />
    </button>
  );
}

function Leaving({ at, blockers, onKept }: { at: string; blockers: string[]; onKept: (next: PersonalData) => void }) {
  const [busy, setBusy] = useState(false);
  async function stay() {
    setBusy(true);
    try {
      const { cancelAccountDeletion: result } = await graphql<CancelAccountDeletion>(CANCEL_ACCOUNT_DELETION);
      if (!result.personalData) {
        toast.error(result.errors[0]?.message ?? FAILED);
        return;
      }
      onKept(result.personalData);
      toast.success("Your account stays");
    } catch {
      toast.error(FAILED);
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="mb-6 space-y-3 rounded-[1.25rem] bg-[#f7e8ae] p-5 text-[#161a17]" data-testid="leaving">
      <p className="font-medium">Your account will be deleted on {day(at)}</p>
      {blockers.length > 0 && (
        <>
          <p className="text-sm">It waits until this is settled:</p>
          <Blockers keys={blockers} />
        </>
      )}
      <Button onClick={stay} disabled={busy}>
        {busy && <Loader2 className="animate-spin" />} Keep my account
      </Button>
    </div>
  );
}

function NotYet({ blockers }: { blockers: string[] }) {
  return (
    <>
      <DialogHeader>
        <DialogTitle>Not just yet</DialogTitle>
        <DialogDescription>This has to be settled before we can delete your account.</DialogDescription>
      </DialogHeader>
      <Blockers keys={blockers} />
    </>
  );
}

function Blockers({ keys }: { keys: string[] }) {
  return (
    <ul className="marker:text-muted-foreground list-disc space-y-2 pl-5 text-sm">
      {keys.map((key) => {
        const { text, link } = blocker(key);
        return (
          <li key={key}>
            {text}{" "}
            {link && (
              <Link href={link.href} className="font-medium underline underline-offset-4">
                {link.label}
              </Link>
            )}
          </li>
        );
      })}
    </ul>
  );
}

// Says what will happen, mails a code, and does it once the code is right.
function Confirm(props: {
  action: PersonalDataAction;
  title: string;
  email: string | null;
  children: React.ReactNode;
  onDone: (next?: PersonalData) => void;
}) {
  const { action, title, email, children, onDone } = props;
  const [mailed, setMailed] = useState<{ id: string; devCode: string | null } | null>(null);
  const [code, setCode] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const errorId = useId();
  const deleting = action === "DELETE";

  async function attempt(work: () => Promise<string | null>) {
    setBusy(true);
    setError(null);
    try {
      setError(await work());
    } catch {
      setError(FAILED);
    } finally {
      setBusy(false);
    }
  }

  const mail = () =>
    attempt(async () => {
      const { startPersonalDataAction: started } = await graphql<
        StartPersonalDataAction,
        { input: { action: PersonalDataAction } }
      >(START_PERSONAL_DATA_ACTION, {
        input: { action },
      });
      if (!started.confirmationId) return started.errors[0]?.message ?? FAILED;
      setCode("");
      setMailed({ id: started.confirmationId, devCode: started.devCode });
      return null;
    });

  const confirm = (value: string) =>
    attempt(async () => {
      const variables: Confirmation = { input: { confirmationId: mailed!.id, code: value } };
      if (deleting) {
        const { scheduleAccountDeletion: result } = await graphql<ScheduleAccountDeletion, Confirmation>(
          SCHEDULE_ACCOUNT_DELETION,
          variables,
        );
        if (!result.personalData) return refuse(result.errors[0]?.message);
        onDone(result.personalData);
        return null;
      }
      const { downloadPersonalData: result } = await graphql<DownloadPersonalData, Confirmation>(
        DOWNLOAD_PERSONAL_DATA,
        variables,
      );
      if (!result.file) return refuse(result.errors[0]?.message);
      save(result.file);
      toast.success("Your file is downloaded");
      onDone();
      return null;
    });

  function refuse(message?: string) {
    setCode("");
    return message ?? FAILED;
  }

  return (
    <>
      <DialogHeader>
        <DialogTitle>{mailed ? "Check your email" : title}</DialogTitle>
        <DialogDescription>
          {mailed ? (
            <>
              Enter the code we sent to <span className="text-foreground font-medium">{email}</span> to{" "}
              {deleting ? "delete your account" : "download your data"}.
            </>
          ) : (
            children
          )}
        </DialogDescription>
      </DialogHeader>
      {mailed && (
        <div className="space-y-4">
          {mailed.devCode && (
            <p className="bg-accent rounded-[1.25rem] px-4 py-3 text-sm">
              Demo code{" "}
              <span className="tabular font-semibold" data-testid="dev-code">
                {mailed.devCode}
              </span>
            </p>
          )}
          <Label htmlFor="confirm-code" className="sr-only">
            Six-digit code
          </Label>
          <OtpInput
            id="confirm-code"
            value={code}
            onChange={(value) => {
              setCode(value);
              if (error) setError(null);
            }}
            onComplete={(value) => void confirm(value)}
            disabled={busy}
            invalid={Boolean(error)}
            autoFocus
            aria-describedby={error ? errorId : undefined}
          />
        </div>
      )}
      {error && (
        <p id={errorId} role="alert" className="text-destructive text-sm">
          {error}
        </p>
      )}
      <Button
        variant={mailed ? "outline" : deleting ? "destructive" : "default"}
        onClick={mail}
        disabled={busy}
        className="w-full"
      >
        {busy && <Loader2 className="animate-spin" />} {mailed ? "Send a new code" : "Email me a code"}
      </Button>
    </>
  );
}

function save(text: string) {
  const link = document.createElement("a");
  link.href = URL.createObjectURL(new Blob([text], { type: "application/json" }));
  link.download = `jwallet-${new Date().toISOString().slice(0, 10)}.json`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 60_000);
}
