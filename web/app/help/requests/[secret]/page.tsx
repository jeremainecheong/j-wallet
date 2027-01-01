import type { Metadata } from "next";
import Link from "next/link";
import { ReplyForm } from "@/components/help/ReplyForm";
import { Said } from "@/components/help/Said";
import { Afresh } from "@/components/shell/Afresh";
import { Soon } from "@/components/shell/Soon";
import { Button } from "@/components/ui/button";
import { Skeleton } from "@/components/ui/skeleton";
import { PAGE } from "@/components/site/page";
import { PublicPage } from "@/components/site/PublicPage";
import { cn } from "@/lib/utils";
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
    <PublicPage>
      <div className={cn(PAGE, "pt-10 md:pt-16")}>
        <div className="mx-auto max-w-[42.5rem]">
          <Soon fallback={<Skeleton className="h-96 rounded-[1.75rem]" />}>
            <Opened params={params} />
          </Soon>
        </div>
      </div>
    </PublicPage>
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
        <h1 className="font-display text-[2.35rem] leading-[0.94] text-balance md:text-[3.25rem]">{gone ? "This link does not open anything" : "We could not open your question"}</h1>
        <p className="text-muted-foreground mt-4 mb-8 max-w-prose text-lg text-pretty">
          {gone ? "It may be cut off, or the conversation is old and has been deleted. Try the button in the email itself." : error.message}
        </p>
        <Button asChild size="lg">
          <Link href="/help/contact">Ask a new question</Link>
        </Button>
      </>
    );
  }
  return (
    <>
      <h1 className="font-display text-[2.35rem] leading-[0.94] text-balance md:text-[3.25rem]">{topicLabel(found.topic)}</h1>
      <p className="text-muted-foreground mt-4 text-lg text-pretty">{STATES[found.state]}</p>
      <p className="text-muted-foreground tabular mt-1 text-sm">Your reference: {found.reference}</p>
      <ol className="mt-10 space-y-4" aria-label="Messages">
        {found.messages.map((message) => (
          <Said key={message.id} who={message.author === "STAFF" ? "jwallet support" : "You"} at={message.at} mine={message.author === "CUSTOMER"}>
            {message.body}
          </Said>
        ))}
      </ol>
      <Afresh>
        <ReplyForm secret={secret} />
      </Afresh>
    </>
  );
}
