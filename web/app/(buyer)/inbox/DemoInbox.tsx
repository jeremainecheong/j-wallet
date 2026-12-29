"use client";

import Link from "next/link";
import { useTheme } from "next-themes";
import { useEffect, useRef, useState } from "react";
import { ArrowLeft, Mail, RefreshCw, X } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Skeleton } from "@/components/ui/skeleton";
import {
  DEMO_EMAIL_QUERY,
  DEMO_INBOX_QUERY,
  type DemoEmail,
  type DemoEmailData,
  type DemoEmailSummary,
  type DemoInboxData,
  type DemoInboxVariables,
} from "@/graphql/emails";
import { graphql } from "@/lib/graphql";
import { cn } from "@/lib/utils";
import { frameHtml } from "./frameHtml";
import { useInboxUrl } from "./useInboxUrl";

const REFRESH_MS = 3_000;

type List =
  | { kind: "loading" }
  | { kind: "off" }
  | { kind: "failed"; message: string }
  // to: the address this list was asked for, so a change of address never shows the old one's emails.
  | { kind: "ready"; to: string; emails: DemoEmailSummary[] };

// Every email the sandbox sent, as the person receiving it would see it. New
// ones turn up by themselves. On a wide screen the newest is open until
// another is picked; on a phone the list comes first.
export function DemoInbox() {
  const [url, go] = useInboxUrl();
  const { to } = url;
  const [list, setList] = useState<List>({ kind: "loading" });
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    let timer: number | undefined;
    async function load() {
      try {
        if (!document.hidden) {
          const { demoInbox } = await graphql<DemoInboxData, DemoInboxVariables>(
            DEMO_INBOX_QUERY,
            { to: to || null },
            { signal: controller.signal },
          );
          if (!demoInbox) return setList({ kind: "off" });
          setList({ kind: "ready", to, emails: demoInbox });
        }
      } catch (error) {
        if (controller.signal.aborted) return;
        // Emails already on screen stay there through a blip.
        setList((now) =>
          now.kind === "ready" && now.to === to
            ? now
            : { kind: "failed", message: error instanceof Error ? error.message : "Something went wrong." },
        );
      }
      if (!controller.signal.aborted) timer = window.setTimeout(load, REFRESH_MS);
    }
    void load();
    return () => {
      controller.abort();
      window.clearTimeout(timer);
    };
  }, [to, attempt]);

  if (list.kind === "off") {
    return (
      <Notice title="This inbox is only for demos" body="Here, jwallet sends real email. Look for it in your own inbox.">
        <Button asChild>
          <Link href="/wallet">Open your wallet</Link>
        </Button>
      </Notice>
    );
  }

  const emails = list.kind === "ready" && list.to === to ? list.emails : null;
  const shown = url.id || emails?.[0]?.id;

  return (
    <div className="space-y-6">
      <header className={cn("flex flex-wrap items-end justify-between gap-4", url.id && "max-md:hidden")}>
        <div className="space-y-1.5">
          <h1 className="font-display text-[2.15rem] leading-[1.1]">Inbox</h1>
          <p className="text-muted-foreground max-w-md text-sm">
            Every email jwallet sends in this demo lands here. Nothing goes to a real address, and anyone using the demo can read
            them.
          </p>
        </div>
        <AddressFilter key={to} to={to} onChange={(next) => go({ to: next, id: "" })} />
      </header>

      {list.kind === "failed" ? (
        <Alert variant="destructive" className="max-w-md">
          <AlertTitle>Could not load the inbox</AlertTitle>
          <AlertDescription>
            {list.message}
            <Button variant="outline" size="sm" className="mt-3" onClick={() => setAttempt((n) => n + 1)}>
              <RefreshCw /> Try again
            </Button>
          </AlertDescription>
        </Alert>
      ) : emails?.length === 0 && !url.id ? (
        <Notice
          title="No emails yet"
          body={
            to
              ? `Nothing has been sent to ${to}. New emails turn up here by themselves.`
              : "Sign in to the wallet or pay for something, and the email turns up here."
          }
        >
          {to ? (
            <Button variant="outline" onClick={() => go({ to: "", id: "" })}>
              Show every address
            </Button>
          ) : (
            <Button asChild>
              <Link href="/wallet">Open the wallet</Link>
            </Button>
          )}
        </Notice>
      ) : (
        <div className="grid grid-cols-1 items-start gap-6 md:grid-cols-[21rem_minmax(0,1fr)]">
          <div className={cn(url.id && "max-md:hidden")}>
            {emails ? <EmailList emails={emails} shown={shown} showTo={!to} onOpen={(id) => go({ to, id })} /> : <ListSkeleton />}
          </div>
          <div className={cn(!url.id && "max-md:hidden")}>
            {shown ? <Reader key={shown} id={shown} onBack={() => go({ to, id: "" })} /> : <ReaderSkeleton />}
          </div>
        </div>
      )}
    </div>
  );
}

function AddressFilter({ to, onChange }: { to: string; onChange: (to: string) => void }) {
  const [value, setValue] = useState(to);
  return (
    <form
      role="search"
      className="relative w-full md:w-72"
      onSubmit={(event) => {
        event.preventDefault();
        onChange(value.trim().toLowerCase());
      }}
    >
      <Input
        type="text"
        inputMode="email"
        autoCapitalize="none"
        autoCorrect="off"
        spellCheck={false}
        enterKeyHint="search"
        aria-label="Show emails to one address"
        placeholder="Show one address"
        value={value}
        onChange={(event) => setValue(event.target.value)}
        className="bg-card h-11 rounded-full pr-11 pl-4"
      />
      {to && (
        <Button
          type="button"
          variant="ghost"
          size="icon"
          aria-label="Show every address"
          className="absolute top-1 right-1 rounded-full"
          onClick={() => onChange("")}
        >
          <X />
        </Button>
      )}
    </form>
  );
}

function EmailList({
  emails,
  shown,
  showTo,
  onOpen,
}: {
  emails: DemoEmailSummary[];
  shown?: string;
  showTo: boolean;
  onOpen: (id: string) => void;
}) {
  return (
    <ul className="surface max-h-[calc(100dvh-14rem)] overflow-y-auto p-1.5" aria-label="Emails, newest first">
      {emails.map((email) => (
        <li key={email.id} className="rise-in">
          <button
            type="button"
            onClick={() => onOpen(email.id)}
            aria-current={email.id === shown ? "true" : undefined}
            data-testid="inbox-row"
            className={cn(
              "focus-visible:ring-ring/50 hover:bg-muted/60 block w-full rounded-[1.125rem] px-3.5 py-3 text-left transition-colors outline-none focus-visible:ring-[3px]",
              email.id === shown && "md:bg-muted md:hover:bg-muted",
            )}
          >
            <span className="flex items-baseline justify-between gap-3">
              <span className="truncate text-sm font-medium">{email.subject}</span>
              <Time at={email.sentAt} className="shrink-0 text-xs" />
            </span>
            <span className="text-muted-foreground mt-0.5 block truncate text-sm">{email.preview}</span>
            {showTo && <span className="text-muted-foreground mt-1 block truncate text-xs">To {email.to}</span>}
          </button>
        </li>
      ))}
    </ul>
  );
}

function Reader({ id, onBack }: { id: string; onBack: () => void }) {
  const [email, setEmail] = useState<DemoEmail | "loading" | "missing">("loading");

  useEffect(() => {
    const controller = new AbortController();
    graphql<DemoEmailData, { id: string }>(DEMO_EMAIL_QUERY, { id }, { signal: controller.signal })
      .then(({ demoEmail }) => setEmail(demoEmail ?? "missing"))
      .catch(() => {
        if (!controller.signal.aborted) setEmail("missing");
      });
    return () => controller.abort();
  }, [id]);

  return (
    <article className="space-y-3">
      <Button variant="ghost" size="sm" className="text-muted-foreground -ml-2 md:hidden" onClick={onBack}>
        <ArrowLeft /> All emails
      </Button>
      {email === "loading" ? (
        <ReaderSkeleton />
      ) : email === "missing" ? (
        <Notice title="This email did not open" body="It may have been cleared from the demo. Pick another one from the list." />
      ) : (
        <div className="surface view-in overflow-hidden">
          <div className="space-y-1 border-b px-5 py-4">
            <h2 className="text-base font-semibold text-balance" data-testid="inbox-subject">
              {email.subject}
            </h2>
            <p className="text-muted-foreground flex flex-wrap justify-between gap-x-4 text-sm">
              <span className="min-w-0 truncate">To {email.to}</span>
              <Time at={email.sentAt} />
            </p>
          </div>
          <EmailBody email={email} />
        </div>
      )}
    </article>
  );
}

// The email in a frame of its own, as tall as its content. The sandbox runs
// no scripts; links open in a new tab.
function EmailBody({ email }: { email: DemoEmail }) {
  const { resolvedTheme } = useTheme();
  const frame = useRef<HTMLIFrameElement>(null);
  const [height, setHeight] = useState(640);

  useEffect(() => {
    const fit = () => {
      const page = frame.current?.contentDocument?.documentElement;
      const content = page?.querySelector("body")?.scrollHeight;
      if (content) setHeight(content);
    };
    const element = frame.current;
    element?.addEventListener("load", fit);
    window.addEventListener("resize", fit);
    fit();
    return () => {
      element?.removeEventListener("load", fit);
      window.removeEventListener("resize", fit);
    };
  }, []);

  return (
    <iframe
      ref={frame}
      title={`Email: ${email.subject}`}
      sandbox="allow-same-origin allow-popups allow-popups-to-escape-sandbox"
      srcDoc={frameHtml(email.html, resolvedTheme === "dark")}
      className="block w-full"
      style={{ height }}
    />
  );
}

// The time for today's emails, the day for older ones.
function Time({ at, className }: { at: string; className?: string }) {
  const date = new Date(at);
  const today = date.toDateString() === new Date().toDateString();
  return (
    <time dateTime={at} title={date.toLocaleString()} className={cn("text-muted-foreground tabular", className)}>
      {today
        ? date.toLocaleTimeString([], { hour: "numeric", minute: "2-digit" })
        : date.toLocaleDateString([], { day: "numeric", month: "short" })}
    </time>
  );
}

function Notice({ title, body, children }: { title: string; body: string; children?: React.ReactNode }) {
  return (
    <div className="surface rise-in mx-auto flex max-w-md flex-col items-center gap-3 px-6 py-12 text-center">
      <span className="bg-muted grid size-12 place-items-center rounded-full">
        <Mail className="size-5" aria-hidden />
      </span>
      <h2 className="font-display text-xl">{title}</h2>
      <p className="text-muted-foreground text-sm">{body}</p>
      {children && <div className="mt-2">{children}</div>}
    </div>
  );
}

function ListSkeleton() {
  return (
    <div className="surface space-y-4 p-5" aria-busy="true" aria-label="Loading emails">
      {[0, 1, 2, 3].map((row) => (
        <div key={row} className="space-y-2">
          <Skeleton className="h-4 w-3/4" />
          <Skeleton className="h-3 w-full" />
        </div>
      ))}
    </div>
  );
}

function ReaderSkeleton() {
  return (
    <div className="surface space-y-4 p-5" aria-busy="true">
      <Skeleton className="h-5 w-1/2" />
      <Skeleton className="h-28 w-full rounded-2xl" />
      <Skeleton className="h-56 w-full rounded-2xl" />
    </div>
  );
}
