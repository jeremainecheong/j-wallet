import type { Metadata } from "next";
import Link from "next/link";
import { EmptyPocket } from "@/components/shell/EmptyPocket";
import { Notice } from "@/components/shell/Notice";
import { Button } from "@/components/ui/button";

export const metadata: Metadata = { title: "Page not found" };

export default function NotFound() {
  return (
    <Notice
      title="Nothing in this pocket."
      picture={<EmptyPocket />}
      actions={
        <>
          <Button asChild size="xl">
            <Link href="/wallet">Open your wallet</Link>
          </Button>
          <Button asChild size="xl" variant="outline">
            <Link href="/">Go to the home page</Link>
          </Button>
        </>
      }
    >
      The page you followed is not here. It may have moved, or the link may be missing a piece.
    </Notice>
  );
}
