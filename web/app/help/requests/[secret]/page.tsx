import type { Metadata } from "next";
import Link from "next/link";
import { Suspense } from "react";
import { ReplyForm } from "@/components/help/ReplyForm";
import { Said } from "@/components/help/Said";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { Band, PAGE } from "@/components/site/Band";
import { ApiError } from "@/lib/edge";
import { helpApi } from "@/lib/help/server";
import { type Conversation, topicLabel } from "@/lib/help/topics";

// The address holds the conversation's secret, so it is not passed on to other sites.
export const metadata: Metadata = { title: "Your question", robots: { index: false }, referrer: "no-referrer" };

type Props = { params: Promise<{ secret: string }> };

const STATES = {
  OPEN: "We have it, and will answer by email.",
  ANSWERED: "We answered. Write back if there is more.",
  CLOSED: "This is finished. Write back to open it again.",
};

export default function ConversationPage({ params }: Props) {
  return (
    <Suspense
      fallback={
        <Band>
          <Skeleton className="h-36 max-w-2xl" />
        </Band>
      }
    >
      <Opened params={params} />
    </Suspense>
  );
}

async function Opened({ params }: Props) {
  const { secret } = await params;
  let found: Conversation;
  try {
    found = await helpApi<Conversation>("/help/link", { secret });
  } catch (error) {
    if (!(error instanceof ApiError)) throw error;
    const gone = error.status === 404;
    return (
      <>
        <Band>
          <h1 className="font-display text-[2.2rem] leading-[1.08] text-balance">{gone ? "This link does not open anything" : "We could not open your question"}</h1>
          <p className="text-muted-foreground mt-4 mb-8 max-w-prose text-pretty">
            {gone ? "It may be cut off, or the conversation is old and has been deleted. Try the button in the email itself." : error.message}
          </p>
          <Button asChild variant="outline">
            <Link href="/help/contact">Ask a new question</Link>
          </Button>
        </Band>
      </>
    );
  }
  return (
    <>
      <Band>
        <p className="text-muted-foreground tabular text-sm">{found.reference}</p>
        <h1 className="font-display mt-1 text-[2.2rem] leading-[1.08] text-balance md:text-[2.75rem]">{topicLabel(found.topic)}</h1>
        <p className="text-muted-foreground mt-3 text-pretty">{STATES[found.state]}</p>
      </Band>
      <div className={PAGE}>
        <div className="max-w-2xl">
          <ol className="mt-10 space-y-4" aria-label="Messages">
            {found.messages.map((message) => (
              <Said key={message.id} who={message.author === "STAFF" ? "jwallet support" : "You"} at={message.at} mine={message.author === "CUSTOMER"}>
                {message.body}
              </Said>
            ))}
          </ol>
          <ReplyForm secret={secret} />
        </div>
      </div>
    </>
  );
}
