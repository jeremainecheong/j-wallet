"use client";

import { useState } from "react";
import { createKey, replaceKey, revokeKey } from "@/app/(merchant)/dashboard/teamActions";
import { Form } from "@/components/Form";
import { Loader2, Plus, RefreshCw } from "@/components/icons";
import { CopyButton } from "@/components/merchant/forms";
import { FormError, useDialogState } from "@/components/merchant/formState";
import { Button } from "@/components/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { useAction } from "@/lib/reach";
import type { ApiKey } from "@/lib/team/types";
import { useToastAction } from "./useToastAction";

export function NewKeyDialog({ merchantId }: { merchantId: string }) {
  const [state, action, pending] = useAction(createKey);
  const dialog = useDialogState(state, pending);
  const secret = dialog.shown?.ok ? dialog.shown.secret : null;
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="sm">
          <Plus /> New key
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-md" {...(secret ? KEEP_OPEN : {})}>
        {secret ? (
          <SecretOnce secret={secret} onDone={dialog.close} />
        ) : (
          <Form action={action} className="grid gap-5">
            <DialogHeader>
              <DialogTitle>New API key</DialogTitle>
              <DialogDescription>Use one key for each place that needs it, so you can replace one without touching the rest.</DialogDescription>
            </DialogHeader>
            <input type="hidden" name="merchantId" value={merchantId} />
            <div className="grid gap-2">
              <Label htmlFor="key-name">Where will you use it?</Label>
              <Input id="key-name" name="name" placeholder="Website" maxLength={100} autoComplete="off" required />
            </div>
            <FormError state={dialog.shown} />
            <DialogFooter>
              <Button type="submit" disabled={pending}>
                {pending && <Loader2 className="animate-spin" />}
                Create key
              </Button>
            </DialogFooter>
          </Form>
        )}
      </DialogContent>
    </Dialog>
  );
}

const GRACE = [
  { value: "0", label: "Right away" },
  { value: "3600", label: "In 1 hour" },
  { value: "86400", label: "In 24 hours" },
  { value: "259200", label: "In 3 days" },
  { value: "604800", label: "In 7 days" },
];

export function KeyActions({ apiKey, merchantId }: { apiKey: ApiKey; merchantId: string }) {
  return (
    <div className="flex justify-end gap-2">
      <ReplaceKeyDialog apiKey={apiKey} merchantId={merchantId} />
      <RevokeKeyDialog apiKey={apiKey} merchantId={merchantId} />
    </div>
  );
}

function ReplaceKeyDialog({ apiKey, merchantId }: { apiKey: ApiKey; merchantId: string }) {
  const [state, action, pending] = useAction(replaceKey);
  const dialog = useDialogState(state, pending);
  const [grace, setGrace] = useState("86400");
  const secret = dialog.shown?.ok ? dialog.shown.secret : null;
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      {/* The dialog outlives its button: it still shows the new secret once the list says this key is on its way out. */}
      {!apiKey.expires_at && (
        <DialogTrigger asChild>
          <Button size="sm" variant="outline" aria-label={`Replace ${apiKey.name}`}>
            <RefreshCw /> Replace
          </Button>
        </DialogTrigger>
      )}
      <DialogContent className="sm:max-w-md" {...(secret ? KEEP_OPEN : {})}>
        {secret ? (
          <SecretOnce secret={secret} onDone={dialog.close} />
        ) : (
          <Form action={action} className="grid gap-5">
            <DialogHeader>
              <DialogTitle>Replace {apiKey.name}</DialogTitle>
              <DialogDescription>You get a new key now. The old one keeps working for as long as you need to switch over.</DialogDescription>
            </DialogHeader>
            <input type="hidden" name="merchantId" value={merchantId} />
            <input type="hidden" name="keyId" value={apiKey.id} />
            <input type="hidden" name="grace" value={grace} />
            <div className="grid gap-2">
              <Label htmlFor={`grace-${apiKey.id}`}>Stop the old key</Label>
              <Select value={grace} onValueChange={setGrace}>
                <SelectTrigger id={`grace-${apiKey.id}`} className="w-full">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {GRACE.map((g) => (
                    <SelectItem key={g.value} value={g.value}>
                      {g.label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
              {grace === "0" && <p className="text-muted-foreground text-xs">Anything still using the old key stops working at once.</p>}
            </div>
            <FormError state={dialog.shown} />
            <DialogFooter>
              <Button type="submit" disabled={pending}>
                {pending && <Loader2 className="animate-spin" />}
                Replace key
              </Button>
            </DialogFooter>
          </Form>
        )}
      </DialogContent>
    </Dialog>
  );
}

function RevokeKeyDialog({ apiKey, merchantId }: { apiKey: ApiKey; merchantId: string }) {
  const [state, action, pending] = useToastAction(revokeKey, `${apiKey.name} is revoked`);
  const dialog = useDialogState(state, pending);
  return (
    <Dialog open={dialog.open} onOpenChange={dialog.onOpenChange}>
      <DialogTrigger asChild>
        <Button size="sm" variant="ghost" className="text-destructive hover:text-destructive" aria-label={`Revoke ${apiKey.name}`}>
          Revoke
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <Form action={action} className="grid gap-5">
          <DialogHeader>
            <DialogTitle>Revoke {apiKey.name}?</DialogTitle>
            <DialogDescription>Anything using this key stops working at once. This cannot be undone.</DialogDescription>
          </DialogHeader>
          <input type="hidden" name="merchantId" value={merchantId} />
          <input type="hidden" name="keyId" value={apiKey.id} />
          <FormError state={dialog.shown} />
          <DialogFooter>
            <Button type="submit" variant="destructive" disabled={pending}>
              {pending && <Loader2 className="animate-spin" />}
              Revoke key
            </Button>
          </DialogFooter>
        </Form>
      </DialogContent>
    </Dialog>
  );
}

// A stray click outside must not lose a key that is shown only once.
const KEEP_OPEN = { showCloseButton: false, onInteractOutside: (event: Event) => event.preventDefault() };

function SecretOnce({ secret, onDone }: { secret: string; onDone: () => void }) {
  return (
    <div className="grid gap-5">
      <DialogHeader>
        <DialogTitle>Copy your key now</DialogTitle>
        <DialogDescription>This is the only time we show it. Keep it on your server, never in an app or a web page.</DialogDescription>
      </DialogHeader>
      <div className="grid gap-3">
        <code className="bg-muted rounded-xl border px-4 py-3 font-mono text-sm break-all select-all" data-testid="api-key-secret">
          {secret}
        </code>
        <CopyButton value={secret} label="Copy key" />
      </div>
      <DialogFooter>
        <Button onClick={onDone}>I have saved it</Button>
      </DialogFooter>
    </div>
  );
}
