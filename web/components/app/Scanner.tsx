"use client";

import { useRouter } from "next/navigation";
import { startTransition, useCallback, useEffect, useRef, useState } from "react";
import { Loader2 } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { useOnline } from "@/lib/app/online";
import { scannedPath } from "@/lib/scan";
import { openReader, type Reader } from "./reader";

type Camera = "starting" | "on" | "refused" | "missing";
const EVERY_MS = 120;
const NOT_OURS = "That code is not from jwallet. Ask the shop to show its payment code.";

// Points the camera at a shop's code and opens its page. Nothing is paid here: the next page shows who and how much.
export function Scanner({ open, onOpenChange }: { open: boolean; onOpenChange: (open: boolean) => void }) {
  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-md" onOpenAutoFocus={(event) => event.preventDefault()}>
        <DialogHeader>
          <DialogTitle>Scan to pay</DialogTitle>
          <DialogDescription>Point your camera at the shop&apos;s code. You see the amount before you pay.</DialogDescription>
        </DialogHeader>
        <Viewfinder onFound={() => onOpenChange(false)} />
      </DialogContent>
    </Dialog>
  );
}

function Viewfinder({ onFound }: { onFound: () => void }) {
  const router = useRouter();
  const online = useOnline();
  const video = useRef<HTMLVideoElement>(null);
  const reader = useRef<Promise<Reader> | null>(null);
  const [camera, setCamera] = useState<Camera>("starting");
  const [attempt, setAttempt] = useState(0);
  const [note, setNote] = useState<string | null>(null);
  const [opening, setOpening] = useState(false);

  // Returns whether a code of ours was found, which ends the search.
  const take = useCallback(
    (texts: string[]) => {
      const path = texts.map((text) => scannedPath(text, window.location.origin)).find(Boolean);
      if (!path) {
        if (texts.length > 0) setNote(NOT_OURS);
        return false;
      }
      navigator.vibrate?.(40);
      setOpening(true);
      // The sheet says "Opening" until the shop's page is there, and goes with the page under it.
      startTransition(() => {
        router.push(path);
        onFound();
      });
      return true;
    },
    [router, onFound],
  );

  useEffect(() => {
    let stopped = false;
    let stream: MediaStream | null = null;
    let timer: ReturnType<typeof setTimeout>;
    const opened = openReader();
    reader.current = opened;

    const look = async () => {
      const picture = video.current;
      try {
        if (picture && picture.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA && !document.hidden) {
          const texts = await (await opened).read(picture);
          if (stopped || take(texts)) return;
        }
      } catch {
        // One bad frame. The next one is on its way.
      }
      if (!stopped) timer = setTimeout(look, EVERY_MS);
    };

    (async () => {
      if (!navigator.mediaDevices?.getUserMedia) return setCamera("missing");
      try {
        stream = await navigator.mediaDevices.getUserMedia({ audio: false, video: { facingMode: { ideal: "environment" }, width: { ideal: 1280 } } });
      } catch (error) {
        if (!stopped) setCamera(error instanceof DOMException && error.name === "NotAllowedError" ? "refused" : "missing");
        return;
      }
      if (stopped || !video.current) return stream.getTracks().forEach((track) => track.stop());
      video.current.srcObject = stream;
      await video.current.play().catch(() => {});
      if (stopped) return;
      setCamera("on");
      void look();
    })();

    return () => {
      stopped = true;
      clearTimeout(timer);
      stream?.getTracks().forEach((track) => track.stop());
      void opened.then((it) => it.close()).catch(() => {});
    };
  }, [attempt, take]);

  async function readPhoto(file: File | undefined) {
    if (!file || !reader.current) return;
    setNote(null);
    try {
      const picture = await createImageBitmap(file);
      const texts = await (await reader.current).read(picture);
      picture.close();
      if (texts.length === 0) setNote("There is no code we can read in that picture.");
      else take(texts);
    } catch {
      setNote("That picture could not be opened.");
    }
  }

  return (
    <div className="grid gap-4">
      <div className="bg-vault relative isolate aspect-square overflow-hidden rounded-3xl text-white" aria-busy={camera === "starting"}>
        <video ref={video} muted playsInline aria-hidden className={camera === "on" ? "size-full object-cover" : "invisible size-full"} />
        {camera === "on" && (
          <div aria-hidden className="absolute inset-[14%] rounded-[2rem] border-[3px] border-[#fff]/90 shadow-[0_0_0_100vmax_oklch(0_0_0/0.35)]" />
        )}
        {camera !== "on" && (
          <div className="absolute inset-0 grid place-items-center p-6 text-center">
            {camera === "starting" ? (
              <Loader2 className="size-8 animate-spin" aria-label="Starting the camera" />
            ) : (
              <div className="space-y-2">
                <p className="text-lg font-semibold">{camera === "refused" ? "The camera is off for jwallet" : "No camera here"}</p>
                <p className="text-vault-muted text-sm">
                  {camera === "refused"
                    ? "Allow it in your browser or phone settings, then try again."
                    : "You can also point your phone's own camera at the code."}
                </p>
                {camera === "refused" && (
                  <Button
                    variant="gold"
                    className="mt-3"
                    onClick={() => {
                      setCamera("starting");
                      setAttempt((n) => n + 1);
                    }}
                  >
                    Try again
                  </Button>
                )}
              </div>
            )}
          </div>
        )}
      </div>
      <p role="status" className="text-center text-sm empty:hidden">
        {opening ? "Opening…" : !online ? "You are offline, so the shop's page cannot open yet." : note}
      </p>
      <label className="text-muted-foreground hover:text-foreground focus-within:ring-ring/50 mx-auto cursor-pointer rounded-full px-4 py-2.5 text-sm font-medium focus-within:ring-[3px]">
        Use a picture of a code
        <input type="file" accept="image/*" className="sr-only" onChange={(event) => void readPhoto(event.target.files?.[0])} />
      </label>
    </div>
  );
}
