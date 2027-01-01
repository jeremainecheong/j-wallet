"use client";

import { useRef, useState } from "react";
import { addPhoto } from "@/app/(till)/till/actions";
import { Loader2, Plus } from "@/components/icons";
import { PHOTO_TYPES, shrink, toBase64 } from "@/lib/products/photo";
import { reach } from "@/lib/reach";
import { cn } from "@/lib/utils";
import { Photo } from "./Photo";

// Sends the picture as soon as it is chosen, so saving the item stays quick.
export function PhotoField({ initial, onBusy }: { initial: string | null; onBusy: (busy: boolean) => void }) {
  const [photo, setPhoto] = useState(initial);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const input = useRef<HTMLInputElement>(null);

  const send = async (file: File | undefined) => {
    if (!file) return;
    setBusy(true);
    onBusy(true);
    setProblem(null);
    try {
      const image = await toBase64(await shrink(file));
      const done = await reach(() => addPhoto(image));
      if (done?.ok) setPhoto(done.id);
      else setProblem(done?.error ?? "The photo could not be saved.");
    } catch (error) {
      setProblem(error instanceof Error ? error.message : "The photo could not be saved.");
    } finally {
      setBusy(false);
      onBusy(false);
      if (input.current) input.current.value = "";
    }
  };

  return (
    <div className="w-32 shrink-0">
      <input type="hidden" name="photo" value={photo ?? ""} />
      <label
        className={cn(
          "bg-muted has-focus-visible:ring-ring/60 relative grid aspect-square w-full cursor-pointer place-items-center overflow-hidden rounded-2xl text-center text-sm has-focus-visible:ring-[3px]",
          !photo && "border border-dashed",
        )}
      >
        {photo && <Photo id={photo} alt="The photo customers see" eager className="absolute inset-0 size-full" />}
        {busy ? (
          <Loader2 className="bg-background/80 size-9 animate-spin rounded-full p-2" aria-label="Saving the photo" />
        ) : (
          !photo && (
            <span className="text-muted-foreground grid justify-items-center gap-1.5">
              <Plus className="size-5" aria-hidden /> Add a photo
            </span>
          )
        )}
        <input ref={input} type="file" accept={PHOTO_TYPES} disabled={busy} aria-label={photo ? "Change the photo" : "Add a photo"} className="sr-only" onChange={(event) => void send(event.target.files?.[0])} />
      </label>
      {photo && !busy && (
        <button type="button" className="text-muted-foreground hover:text-foreground mt-1 min-h-8 w-full text-sm underline underline-offset-4" onClick={() => setPhoto(null)}>
          Remove photo
        </button>
      )}
      <p role="status" className="text-destructive mt-1 text-xs text-pretty">
        {problem}
      </p>
    </div>
  );
}
