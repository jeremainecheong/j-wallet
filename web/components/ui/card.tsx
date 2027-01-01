import * as React from "react";

import { cn } from "@/lib/utils";

// A part of a page: a line above it and its title. Nothing lies in a box. side: what it is stands on the left and the rest
// beside it, for pages of settings.
function Card({ className, side, ...props }: React.ComponentProps<"div"> & { side?: boolean }) {
  return (
    <div
      data-slot="card"
      className={cn(
        "flex flex-col gap-5 border-t pt-7",
        side && "lg:grid lg:grid-cols-[17rem_minmax(0,42.5rem)] lg:gap-x-14 lg:*:col-start-2 lg:*:data-[slot=card-header]:col-start-1 lg:*:data-[slot=card-header]:self-start",
        className,
      )}
      {...props}
    />
  );
}

function CardHeader({ className, ...props }: React.ComponentProps<"div">) {
  return (
    <div
      data-slot="card-header"
      className={cn(
        "@container/card-header grid auto-rows-min grid-rows-[auto_auto] items-start gap-1.5 has-data-[slot=card-action]:grid-cols-[1fr_auto] big-text:has-data-[slot=card-action]:grid-cols-1 [.border-b]:pb-6",
        className,
      )}
      {...props}
    />
  );
}

function CardTitle({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-title" className={cn("text-[1.15rem] leading-tight font-semibold tracking-tight", className)} {...props} />;
}

function CardDescription({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-description" className={cn("text-muted-foreground text-sm text-pretty", className)} {...props} />;
}

function CardAction({ className, ...props }: React.ComponentProps<"div">) {
  return (
    <div
      data-slot="card-action"
      className={cn("col-start-2 row-span-2 row-start-1 self-start justify-self-end big-text:col-start-1 big-text:row-start-auto big-text:justify-self-start", className)}
      {...props}
    />
  );
}

function CardContent({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-content" className={className} {...props} />;
}

function CardFooter({ className, ...props }: React.ComponentProps<"div">) {
  return <div data-slot="card-footer" className={cn("flex items-center [.border-t]:pt-5", className)} {...props} />;
}

export { Card, CardHeader, CardFooter, CardTitle, CardAction, CardDescription, CardContent };
