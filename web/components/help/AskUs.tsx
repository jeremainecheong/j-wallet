import Link from "next/link";
import { Button } from "@/components/ui/button";

/** The way out of every help page: a person. */
export function AskUs({ topic }: { topic?: string }) {
  return (
    <section className="pink-paper mt-16 flex flex-wrap items-center justify-between gap-6 rounded-[2rem] p-7 md:mt-24 md:p-10">
      <div>
        <h2 className="font-display text-2xl md:text-3xl">Still stuck?</h2>
        <p className="text-muted-foreground mt-2 max-w-md text-pretty">Write to us. A person reads it and answers by email.</p>
      </div>
      <Button asChild size="lg">
        <Link href={topic ? `/help/contact?topic=${topic}` : "/help/contact"}>Ask a question</Link>
      </Button>
    </section>
  );
}
