import { ChevronRight } from "@/components/icons";
import type { Field } from "@/lib/docs/spec";

/** Parameters or answer fields, with nested objects folded away. */
export function Fields({ title, fields, marks = false }: { title: string; fields: Field[]; marks?: boolean }) {
  if (fields.length === 0) return null;
  return (
    <section className="mt-8">
      <h3 className="text-muted-foreground mb-1 text-xs font-semibold tracking-[0.12em] uppercase">{title}</h3>
      <FieldList fields={fields} marks={marks} />
    </section>
  );
}

export function FieldList({ fields, marks }: { fields: Field[]; marks: boolean }) {
  return (
    <dl className="divide-y">
      {fields.map((field) => (
        <div key={field.name} className="py-3.5">
          <dt className="flex flex-wrap items-baseline gap-x-2.5 gap-y-1">
            <code className="font-mono text-sm font-semibold wrap-anywhere">{field.name}</code>
            <span className="text-muted-foreground text-xs">{field.type}</span>
            {marks && field.required && <span className="text-xs font-semibold">required</span>}
          </dt>
          <dd className="text-muted-foreground mt-1 text-sm leading-6 text-pretty">
            {field.description}
            {field.values.length > 1 && (
              <span className="mt-1.5 flex flex-wrap gap-1.5">
                {field.values.map((value) => (
                  <code key={value} className="bg-muted text-foreground rounded-md px-1.5 font-mono text-xs leading-5">
                    {value}
                  </code>
                ))}
              </span>
            )}
            {field.defaultValue && (
              <span className="mt-1 block">
                Default <code className="text-foreground font-mono text-xs">{field.defaultValue}</code>
              </span>
            )}
            {field.children.length > 0 && (
              <details className="group/fields mt-2">
                <summary className="text-foreground inline-flex min-h-8 cursor-pointer list-none items-center gap-1 text-sm font-medium [&::-webkit-details-marker]:hidden">
                  <ChevronRight className="size-4 transition-transform group-open/fields:rotate-90 motion-reduce:transition-none" aria-hidden />
                  Fields of {field.name}
                </summary>
                <div className="mt-1 border-l pl-4">
                  <FieldList fields={field.children} marks={marks} />
                </div>
              </details>
            )}
          </dd>
        </div>
      ))}
    </dl>
  );
}
