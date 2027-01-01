import Image from "next/image";
import Link from "next/link";
import { Button } from "@/components/ui/button";

const contact = (topic?: string) => (topic ? `/help/contact?topic=${topic}` : "/help/contact");

/** The way out of the help centre: a person. */
export function AskUs() {
  return (
    <section className="mt-20 grid items-center gap-8 md:mt-28 md:grid-cols-[minmax(0,26rem)_1fr] md:gap-16 lg:gap-24">
      <Image
        src="/art/photos/person-support.webp"
        width={1200}
        height={1500}
        sizes="(min-width: 48rem) 26rem, 100vw"
        alt=""
        className="bg-shelf w-full rounded-[1.25rem] object-cover object-[50%_20%] max-md:aspect-[5/4]"
      />
      <div>
        <h2 className="font-display text-[2.15rem] leading-[0.94] text-balance md:text-[3.25rem]">Still stuck? Ask a person</h2>
        <p className="text-muted-foreground mt-4 max-w-md text-lg text-pretty">Write to us in your own words. Somebody reads it and answers by email. You do not need an account.</p>
        <Button asChild size="xl" className="mt-8">
          <Link href={contact()}>Ask a question</Link>
        </Button>
      </div>
    </section>
  );
}

/** The same way out, in one line under an article. */
export function AskUsLine({ topic }: { topic?: string }) {
  return (
    <p className="mt-12 text-pretty">
      Not what you were looking for?{" "}
      <Link href={contact(topic)} className="font-medium underline underline-offset-4">
        Ask us
      </Link>
      . A person reads it and answers by email.
    </p>
  );
}
