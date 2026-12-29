import { cn } from "@/lib/utils";

// The till's quieter screens: a title and its action over one readable column.
export function TillPage({ title, description, action, children, className }: { title: string; description?: string; action?: React.ReactNode; children: React.ReactNode; className?: string }) {
  return (
    <div className={cn("view-in mx-auto w-full max-w-4xl space-y-6 px-4 py-6 md:px-6 md:py-10", className)}>
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div className="space-y-1.5">
          <h1 className="font-display text-3xl leading-[1.1]">{title}</h1>
          {description && <p className="text-muted-foreground max-w-xl text-pretty">{description}</p>}
        </div>
        {action}
      </div>
      {children}
    </div>
  );
}
