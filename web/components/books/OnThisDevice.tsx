"use client";

import { useEffect, useState } from "react";
import { type Failure, ProofError } from "@/lib/books/proof";
import { checkRecord } from "@/lib/books/check";
import { lastSeen } from "@/lib/books/record";
import { saveFile } from "@/lib/books/save";
import { FAILED, historyWords } from "@/lib/books/words";
import { Button } from "@/components/ui/button";

type State = { text: string; failure?: Failure };

// The record as this page got it, held against what this device saw before.
export function OnThisDevice({ checkpoint, publicKey }: { checkpoint: string; publicKey: string }) {
  const [state, setState] = useState<State>({ text: "Your device is checking it now." });
  useEffect(() => {
    checkRecord({ checkpoint, public_key: publicKey })
      .then((compared) => setState({ text: historyWords(compared) }))
      .catch((error) =>
        setState(error instanceof ProofError ? { failure: error.failure, text: `${FAILED[error.failure].title}. ${FAILED[error.failure].text}` } : { text: "Your device could not check it just now. Reload the page to try again." }),
      );
  }, [checkpoint, publicKey]);
  return (
    <div aria-live="polite">
      <p className="text-muted-foreground max-w-lg text-pretty">{state.text}</p>
      {state.failure === "history" && (
        <Button variant="secondary" className="mt-4" onClick={() => saveFile("jwallet-seen.json", lastSeen())}>
          Save what this device remembers
        </Button>
      )}
    </div>
  );
}
