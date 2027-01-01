import { ViewTransition } from "react";
import { PublicFooter } from "./PublicFooter";
import { PublicHeader } from "./PublicHeader";

/** A public page between its header and the footer. over: a picture at its top, which the header lies on. */
export function PublicPage({ over, children }: { over?: "picture" | "band"; children: React.ReactNode }) {
  return (
    <ViewTransition enter="page" exit="page" default="none">
      <div className="flex min-h-dvh flex-col">
        <PublicHeader over={over} />
        <main className="flex-1 pb-20 md:pb-28">{children}</main>
        <PublicFooter />
      </div>
    </ViewTransition>
  );
}
