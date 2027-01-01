"use client";

import { useRouter } from "next/navigation";
import { Fragment } from "react";

/** Next keeps the last pages with everything that was typed and shown on them, and brings them back however they are opened. With
    the browser's back button that is right. Opened by a link, a page starts over: a payment link asks for the next payment
    instead of showing the last one as paid, and a new invoice is an empty one. */
export function Afresh({ children }: { children: React.ReactNode }) {
  return <Fragment key={useRouter().bfcacheId}>{children}</Fragment>;
}
