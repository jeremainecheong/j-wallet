"use client";

import Link from "next/link";
import { useSyncExternalStore } from "react";
import { toast } from "sonner";
import { Download, ExternalLink, Send } from "@/components/icons";
import { CopyButton } from "@/components/merchant/forms";
import { Button } from "@/components/ui/button";
import { qrFor, qrSvg } from "@/lib/qr";
import { QrImage } from "./QrImage";

const never = () => () => {};

function save(blob: Blob, name: string) {
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = name;
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}

// A square PNG, large enough to print across a page.
async function png(svg: string): Promise<Blob> {
  const image = new Image();
  image.src = `data:image/svg+xml,${encodeURIComponent(svg)}`;
  await image.decode();
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = 1200;
  canvas.getContext("2d")!.drawImage(image, 0, 0, 1200, 1200);
  return new Promise((resolve, reject) => canvas.toBlob((blob) => (blob ? resolve(blob) : reject(new Error("No image"))), "image/png"));
}

// Everything a shop does with a link: scan it, send it, print it.
export function ShareLink({ url, title }: { url: string; title: string }) {
  const qr = qrFor(url);
  const canShare = useSyncExternalStore(never, () => typeof navigator.share === "function", () => false);
  const file = `${title.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "") || "payment-link"}-qr`;
  return (
    <div className="grid grid-cols-1 gap-4">
      <div className="mx-auto w-full max-w-56 overflow-hidden rounded-2xl ring-1 ring-black/8">
        <QrImage qr={qr} label={`QR code for ${title}`} />
      </div>
      <div className="bg-muted flex items-center gap-2 rounded-xl py-1.5 pr-1.5 pl-3">
        <code className="min-w-0 flex-1 truncate font-mono text-xs">{url.replace(/^https?:\/\//, "")}</code>
        <CopyButton value={url} label="Copy link" />
      </div>
      <div className="grid grid-cols-2 gap-2">
        {canShare && (
          <Button
            type="button"
            className="col-span-2"
            onClick={() => navigator.share({ title, url }).catch(() => {}) /* closing the share sheet is not a failure */}
          >
            <Send /> Share
          </Button>
        )}
        <Button asChild variant="outline">
          <Link href={`${new URL(url).pathname}/poster`} target="_blank">
            Print a poster
          </Link>
        </Button>
        <Button asChild variant="outline">
          <Link href={new URL(url).pathname} target="_blank">
            <ExternalLink /> See it as a buyer
          </Link>
        </Button>
        <Button
          type="button"
          variant="ghost"
          onClick={() =>
            void png(qrSvg(qr))
              .then((blob) => save(blob, `${file}.png`))
              .catch(() => toast.error("Could not make the image. Download the SVG instead."))
          }
        >
          <Download /> PNG
        </Button>
        <Button type="button" variant="ghost" onClick={() => save(new Blob([qrSvg(qr)], { type: "image/svg+xml" }), `${file}.svg`)}>
          <Download /> SVG
        </Button>
      </div>
    </div>
  );
}
