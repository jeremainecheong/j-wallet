import { Afresh } from "@/components/shell/Afresh";
import { cn } from "@/lib/utils";

// The till's quieter screens: a title and its action over one readable column.
export function TillPage({ title, description, action, children, className }: { title: string; description?: string; action?: React.ReactNode; children: React.ReactNode; className?: string }) {
  return (
    <div className={cn("navy-panels view-in mx-auto w-full max-w-4xl space-y-8 px-4 py-6 md:px-6 md:py-10", className)}>
      <Afresh>
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div className="space-y-1.5">
            <h1 className="font-display text-[2.1rem] leading-[0.95] md:text-[2.5rem]">{title}</h1>
            {description && <p className="text-muted-foreground max-w-xl text-pretty">{description}</p>}
          </div>
          {action}
        </div>
        {children}
      </Afresh>
    </div>
  );
}
