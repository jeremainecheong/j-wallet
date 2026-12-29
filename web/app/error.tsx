"use client";

import Link from "next/link";
import { useEffect } from "react";
import { Notice } from "@/components/shell/Notice";
import { Button } from "@/components/ui/button";

export default function ErrorPage({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  useEffect(() => console.error(error), [error]);
  return (
    <Notice
      title="That did not go to plan."
      actions={
        <>
          <Button size="lg" variant="gold" onClick={reset}>
            Try again
          </Button>
          <Button asChild size="lg" variant="vault">
            <Link href="/">Go to the home page</Link>
          </Button>
        </>
      }
    >
      Something broke on this page. If you were paying, check your activity before you pay again.
    </Notice>
  );
}
