import type { Metadata } from "next";
import { Suspense } from "react";
import { ContactForm } from "@/components/help/ContactForm";
import { Skeleton } from "@/components/ui/skeleton";
import { Band, PAGE } from "@/components/site/Band";
import { cn } from "@/lib/utils";
import { TOPICS } from "@/lib/help/topics";

export const metadata: Metadata = { title: "Contact us", description: "Ask a person at jwallet. You do not need an account." };

type Props = { searchParams: Promise<{ topic?: string | string[] }> };

export default function ContactPage({ searchParams }: Props) {
  return (
    <>
      <Band>
        <h1 className="font-display text-[2.4rem] leading-[1.06] text-balance md:text-[3.5rem]">Ask us anything</h1>
        <p className="text-muted-foreground mt-4 max-w-sm text-lg text-pretty">A person reads it and answers by email. You do not need an account.</p>
      </Band>
      <div className={cn(PAGE, "pt-10 md:pt-14")}>
        <div className="max-w-2xl">
          <Suspense fallback={<Skeleton className="h-[34rem] rounded-3xl" />}>
            <WithTopic searchParams={searchParams} />
          </Suspense>
        </div>
      </div>
    </>
  );
}

async function WithTopic({ searchParams }: Props) {
  const { topic } = await searchParams;
  return <ContactForm topic={TOPICS.find((one) => one.value === topic)?.value ?? ""} />;
}
