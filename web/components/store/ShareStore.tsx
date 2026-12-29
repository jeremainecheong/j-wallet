"use client";

import { QrCode } from "@/components/icons";
import { ShareLink } from "@/components/links/ShareLink";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";

export function ShareStore({ url }: { url: string }) {
  return (
    <Dialog>
      <DialogTrigger asChild>
        <Button className="bg-gold text-gold-foreground hover:bg-gold/90">
          <QrCode /> Share
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md">
        <DialogHeader>
          <DialogTitle>Send customers here</DialogTitle>
          <DialogDescription>Put the code in your window or on the tables, and the link in your profile.</DialogDescription>
        </DialogHeader>
        <ShareLink url={url} title="Our store" />
      </DialogContent>
    </Dialog>
  );
}
