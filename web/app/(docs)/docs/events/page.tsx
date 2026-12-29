import type { Metadata } from "next";
import { Code } from "@/components/docs/Code";
import { FieldList } from "@/components/docs/Fields";
import { A, DocTitle } from "@/components/docs/prose";
import { slugify } from "@/lib/docs/slug";
import { events } from "@/lib/docs/spec";

export const metadata: Metadata = { title: "Event types", description: "Every event jwallet can send to your webhook endpoint." };

export default function EventsPage() {
  const families = Map.groupBy(events, (event) => event.type.split(".")[0]);
  return (
    <>
      <DocTitle title="Event types">
        Every event jwallet can send to your <A href="/docs/webhooks">webhook endpoint</A>. New types are added over time, so accept the
        ones you do not know and ignore them.
      </DocTitle>
      <div className="space-y-20">
        {[...families].map(([family, members]) => (
          <section key={family} aria-labelledby={`${family}-events`} className="grid gap-x-12 gap-y-6 border-t pt-8 xl:grid-cols-2">
            <div className="min-w-0">
              <h2 id={`${family}-events`} className="mb-2 text-2xl font-semibold tracking-tight capitalize">
                {family}
              </h2>
              <dl className="divide-y">
                {members.map((event) => (
                  <div key={event.type} id={slugify(event.type)} className="target:bg-accent scroll-mt-28 rounded-lg py-3.5 transition-colors target:-mx-3 target:px-3">
                    <dt className="font-mono text-sm font-semibold wrap-anywhere">{event.type}</dt>
                    <dd className="text-muted-foreground mt-1 text-sm leading-6 text-pretty">{event.description}</dd>
                  </div>
                ))}
              </dl>
              <details className="mt-4">
                <summary className="hover:bg-accent -mx-3 flex min-h-11 cursor-pointer items-center rounded-full px-3 text-sm font-medium">
                  Fields in data
                </summary>
                <FieldList fields={members[0].fields} marks={false} />
              </details>
            </div>
            <div className="min-w-0 xl:sticky xl:top-24 xl:self-start">
              <Code title={members[0].type} language="json">
                {JSON.stringify(members[0].example, null, 2)}
              </Code>
            </div>
          </section>
        ))}
      </div>
    </>
  );
}
