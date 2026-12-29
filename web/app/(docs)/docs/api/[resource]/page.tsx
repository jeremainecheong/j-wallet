import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { Code, Samples } from "@/components/docs/Code";
import { Fields } from "@/components/docs/Fields";
import { DocTitle } from "@/components/docs/prose";
import { samplesFor } from "@/lib/docs/samples";
import { tags, type Operation } from "@/lib/docs/spec";

type Props = { params: Promise<{ resource: string }> };

export const generateStaticParams = () => tags.map((tag) => ({ resource: tag.slug }));

async function tagFor(params: Props["params"]) {
  const { resource } = await params;
  return tags.find((tag) => tag.slug === resource) ?? notFound();
}

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const tag = await tagFor(params);
  return { title: tag.name, description: tag.description };
}

export default async function ReferencePage({ params }: Props) {
  const tag = await tagFor(params);
  return (
    <>
      <DocTitle title={tag.name}>{tag.description}</DocTitle>
      <nav aria-label="Endpoints" className="mb-20 max-w-2xl divide-y border-y">
        {tag.operations.map((op) => (
          <a key={op.id} href={`#${op.slug}`} className="hover:bg-accent flex min-h-11 flex-wrap items-center gap-x-4 px-2 py-2 transition-colors">
            <span className="grow text-sm font-medium">{op.summary}</span>
            <Endpoint op={op} />
          </a>
        ))}
      </nav>
      <div className="space-y-24">
        {tag.operations.map((op) => (
          <OperationSection key={op.id} op={op} />
        ))}
      </div>
    </>
  );
}

function Endpoint({ op }: { op: Operation }) {
  return (
    <span className="text-muted-foreground font-mono text-xs wrap-anywhere">
      <span className="text-foreground font-semibold">{op.verb.toUpperCase()}</span> {op.path}
    </span>
  );
}

function OperationSection({ op }: { op: Operation }) {
  return (
    <section id={op.slug} aria-labelledby={`${op.slug}-title`} className="grid scroll-mt-28 gap-x-12 gap-y-8 border-t pt-10 xl:grid-cols-2">
      <div className="min-w-0">
        <h2 id={`${op.slug}-title`} className="mb-2 text-2xl font-semibold tracking-tight">
          {op.summary}
        </h2>
        <Endpoint op={op} />
        {op.description && <p className="mt-4 max-w-xl leading-7 text-pretty">{op.description}</p>}
        <Fields title="In the address" fields={op.pathFields} marks />
        <Fields title="Query" fields={op.queryFields} marks />
        <Fields title="Body" fields={op.bodyFields} marks />
        <details className="group mt-8">
          <summary className="hover:bg-accent -mx-3 flex min-h-11 cursor-pointer items-center rounded-full px-3 text-sm font-medium">What comes back</summary>
          <Fields title="Answer" fields={op.responseFields} />
          <Fields
            title="Errors"
            fields={op.errors.map(({ status, description }) => ({
              name: status,
              type: "",
              required: false,
              description,
              values: [],
              children: [],
            }))}
          />
        </details>
      </div>
      <div className="min-w-0 space-y-4 xl:sticky xl:top-24 xl:self-start">
        <Samples samples={samplesFor(op)} label={`${op.summary} in`} />
        <Code title="Answer" language="json">
          {JSON.stringify(op.responseExample, null, 2)}
        </Code>
      </div>
    </section>
  );
}
