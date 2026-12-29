"use client";

import Script from "next/script";
import { attributes, type ButtonStyle } from "@/lib/embed/snippet";

declare module "react" {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace JSX {
    interface IntrinsicElements {
      "jwallet-button": React.DetailedHTMLProps<React.HTMLAttributes<HTMLElement>, HTMLElement> & { link: string; look?: string; shape?: string; layout?: string; "success-url"?: string };
    }
  }
}

// The real button from public/embed/v1.js, on a page of ours.
export function BuyButton({ code, style }: { code: string; style: ButtonStyle }) {
  return (
    <>
      <Script src="/embed/v1.js" strategy="afterInteractive" />
      <jwallet-button key={code} link={code} {...attributes(style)}>
        <a href={`/pay/${code}`}>{style.label.trim() || "Buy now"}</a>
      </jwallet-button>
    </>
  );
}
