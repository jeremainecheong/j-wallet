"use client";

import { QrCode } from "@/components/icons";
import { ShareLink } from "@/components/links/ShareLink";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";

export function ShareStore({ url }: { url: string }) {
  return (
    <Dialog>
      <DialogTrigger asChild>
        <Button size="lg">
          <QrCode /> Share
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Send customers here</DialogTitle>
          <DialogDescription>Put the code in your window or on the counter, and the link in your profile.</DialogDescription>
        </DialogHeader>
        <ShareLink url={url} title="Our store" />
      </DialogContent>
    </Dialog>
  );
}
