import { cn } from "@/lib/utils";

// What goes under a Band, on the same lines.
export const PAGE = "mx-auto w-full max-w-6xl px-5";

// The leather across the top of a light page, under its header (PublicHeader over="band").
export function Band({ children, className }: { children: React.ReactNode; className?: string }) {
  return (
    <div className="dark bg-brand seam text-foreground">
      <div className={cn(PAGE, "pt-28 pb-14 md:pt-40 md:pb-20", className)}>{children}</div>
    </div>
  );
}
