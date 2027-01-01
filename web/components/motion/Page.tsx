import { ViewTransition } from "react";

/** A page that leaves and arrives instead of being swapped (app/motion.css, "page"). It has to be around everything else on the
    page, or the browser has nothing to move. */
export const Page = ({ children }: { children: React.ReactNode }) => (
  <ViewTransition enter="page" exit="page" default="none">
    {children}
  </ViewTransition>
);
