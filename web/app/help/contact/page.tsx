import type { Metadata } from "next";
import Image from "next/image";
import { ContactForm } from "@/components/help/ContactForm";
import { Afresh } from "@/components/shell/Afresh";
import { Soon } from "@/components/shell/Soon";
import { PAGE } from "@/components/site/page";
import { PublicPage } from "@/components/site/PublicPage";
import { Skeleton } from "@/components/ui/skeleton";
import { cn } from "@/lib/utils";
import { TOPICS } from "@/lib/help/topics";

export const metadata: Metadata = { title: "Contact us", description: "Ask a person at jwallet. You do not need an account." };

type Props = { searchParams: Promise<{ topic?: string | string[] }> };

export default function ContactPage({ searchParams }: Props) {
  return (
    <PublicPage>
      <div className={cn(PAGE, "grid gap-x-16 pt-10 md:pt-16 lg:grid-cols-[minmax(0,35rem)_1fr] lg:gap-x-24")}>
        <div>
          <h1 className="font-display text-[2.75rem] leading-[0.92] text-balance md:text-[4rem]">Ask us anything</h1>
          <p className="text-muted-foreground mt-4 mb-9 max-w-md text-lg text-pretty md:mb-11">A person reads it and answers by email. You do not need an account.</p>
          <Soon fallback={<Skeleton className="h-[34rem] rounded-[1.75rem]" />}>
            <Afresh>
              <WithTopic searchParams={searchParams} />
            </Afresh>
          </Soon>
        </div>
        <Image
          src="/art/photos/person-support.webp"
          width={1200}
          height={1500}
          sizes="(min-width: 64rem) 28rem, 1px"
          alt=""
          className="bg-shelf sticky top-24 w-full rounded-[1.25rem] object-cover max-lg:hidden"
        />
      </div>
    </PublicPage>
  );
}

async function WithTopic({ searchParams }: Props) {
  const { topic } = await searchParams;
  return <ContactForm topic={TOPICS.find((one) => one.value === topic)?.value ?? ""} />;
}
