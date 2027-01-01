"use client";

import { useEffect, useRef, useState } from "react";
import { toast } from "sonner";
import { changeFeature } from "@/app/(ops)/features/actions";
import { Form } from "@/components/Form";
import { AlertCircle, Loader2, Plus, Search } from "@/components/icons";
import { Alert, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Dialog, DialogClose, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import type { ActionResult } from "@/lib/actionResult";
import type { CustomerMatch, CustomerSearchResult } from "@/lib/ops/customers";
import { SHARES, shareWords, type Change, type Feature } from "@/lib/ops/features";
import { useAction } from "@/lib/reach";

type Switch = Pick<Feature, "key" | "name" | "off" | "version">;
type ButtonLook = Pick<React.ComponentProps<typeof Button>, "variant" | "size" | "aria-label">;

const CHOICE = "hover:bg-accent/60 has-checked:bg-accent flex min-h-11 cursor-pointer items-center gap-3 rounded-xl px-3 text-sm";

/** A button that says what it is about to do before it does it. */
function ChangeDialog({ feature, change, look, button, title, description, submit, done, shop, children }: {
  feature: Switch;
  change: Change;
  look?: ButtonLook;
  button: React.ReactNode;
  title: string;
  description: string;
  submit: string;
  done: string;
  shop?: string;
  children?: React.ReactNode;
}) {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button variant="outline" {...look}>
          {button}
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          <DialogDescription>{description}</DialogDescription>
        </DialogHeader>
        <ChangeForm feature={feature} change={change} shop={shop} submit={submit} done={done} close={() => setOpen(false)}>
          {children}
        </ChangeForm>
      </DialogContent>
    </Dialog>
  );
}

function ChangeForm({ feature, change, shop, submit, done, close, children }: {
  feature: Switch;
  change: Change;
  shop?: string;
  submit: string;
  done: string;
  close: () => void;
  children?: React.ReactNode;
}) {
  const [state, action, pending] = useAction(changeFeature);
  useEffect(() => {
    if (!state?.ok) return;
    toast.success(done);
    close();
  }, [state, done, close]);
  const off = change === "STOP" || change === "SHOP_OFF";
  return (
    <Form action={action} className="grid gap-5">
      <input type="hidden" name="key" value={feature.key} />
      <input type="hidden" name="change" value={change} />
      <input type="hidden" name="version" value={feature.version} />
      {shop && <input type="hidden" name="merchant_id" value={shop} />}
      {children}
      <div className="grid gap-2">
        <Label htmlFor="change-note">Why, for other staff</Label>
        <Textarea id="change-note" name="note" maxLength={500} rows={2} />
      </div>
      <Refused state={state} />
      <DialogFooter>
        <DialogClose asChild>
          <Button type="button" variant="ghost">
            Cancel
          </Button>
        </DialogClose>
        <Button type="submit" variant={off ? "destructive" : "default"} disabled={pending}>
          {pending && <Loader2 className="animate-spin" />} {submit}
        </Button>
      </DialogFooter>
    </Form>
  );
}

export function StopFeature({ feature }: { feature: Switch }) {
  return (
    <ChangeDialog
      feature={feature}
      change="STOP"
      look={{ variant: "destructive", size: "lg" }}
      button="Turn off for everyone"
      title={`Turn off ${feature.name.toLowerCase()}?`}
      description={`${feature.off} It takes effect within a second, and you can undo it.`}
      submit="Turn off for everyone"
      done={`${feature.name} are off for everyone.`}
    />
  );
}

export function StartFeature({ feature, who }: { feature: Switch; who: string }) {
  return (
    <ChangeDialog
      feature={feature}
      change="START"
      look={{ variant: "default", size: "lg" }}
      button="Turn on again"
      title={`Turn on ${feature.name.toLowerCase()} again?`}
      description={`It goes back to how it was set before: ${who.toLowerCase()}. Make sure that what went wrong is mended.`}
      submit="Turn on again"
      done={`${feature.name} are on again.`}
    />
  );
}

export function ShareOfShops({ feature, share }: { feature: Switch; share: number }) {
  return (
    <ChangeDialog
      feature={feature}
      change="PERCENTAGE"
      button="Change"
      look={{ "aria-label": "Change how many shops have it", size: "sm" }}
      title="Who should have it?"
      description="Going up only ever adds shops, so nobody who has it loses it. Shops chosen one by one stay as they are."
      submit="Save"
      done="Saved. It counts from now on."
    >
      <fieldset className="grid">
        <legend className="sr-only">Who should have it?</legend>
        {(SHARES.includes(share) ? SHARES : [...SHARES, share].sort((a, b) => a - b)).map((value) => (
          <label key={value} className={CHOICE}>
            <input type="radio" name="percentage" value={value} required defaultChecked={value === share} className="accent-primary size-4 shrink-0" />
            {shareWords(value)}
          </label>
        ))}
      </fieldset>
    </ChangeDialog>
  );
}

/** What can be done about one shop that has the feature, or has not. */
export function ShopSwitch({ feature, shop, on, chosen }: { feature: Switch; shop: { id: string; name: string }; on: boolean; chosen: boolean }) {
  const words = feature.name.toLowerCase();
  return (
    <span className="flex flex-wrap gap-2">
      {chosen && (
        <ChangeDialog
          feature={feature}
          change="SHOP_CLEAR"
          shop={shop.id}
          look={{ variant: "ghost", size: "sm", "aria-label": `Treat ${shop.name} like other shops: ${words}` }}
          button="Like other shops"
          title={`Treat ${shop.name} like other shops?`}
          description={`Whether they have ${words} then goes by what is set for everyone.`}
          submit="Like other shops"
          done={`${shop.name} goes with the other shops again.`}
        />
      )}
      {on ? (
        <ChangeDialog
          feature={feature}
          change="SHOP_OFF"
          shop={shop.id}
          look={{ size: "sm", "aria-label": `Turn off ${words} for ${shop.name}` }}
          button="Turn off"
          title={`Turn off ${words} for ${shop.name}?`}
          description={`${feature.off} Other shops notice nothing.`}
          submit="Turn off"
          done={`${feature.name} are off for ${shop.name}.`}
        />
      ) : (
        <ChangeDialog
          feature={feature}
          change="SHOP_ON"
          shop={shop.id}
          look={{ size: "sm", "aria-label": `Turn on ${words} for ${shop.name}` }}
          button="Turn on"
          title={`Turn on ${words} for ${shop.name}?`}
          description="They have it from now on, whatever is set for other shops, unless it is off for everyone."
          submit="Turn on"
          done={`${feature.name} are on for ${shop.name}.`}
        />
      )}
    </span>
  );
}

/** Finds a shop by its name and decides about it. */
export function ChooseShop({ feature }: { feature: Switch }) {
  const [open, setOpen] = useState(false);
  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <DialogTrigger asChild>
        <Button variant="outline" size="sm">
          <Plus /> Choose a shop
        </Button>
      </DialogTrigger>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Choose a shop</DialogTitle>
          <DialogDescription>It keeps what you choose, whatever is set for other shops.</DialogDescription>
        </DialogHeader>
        <FindShop feature={feature} close={() => setOpen(false)} />
      </DialogContent>
    </Dialog>
  );
}

function FindShop({ feature, close }: { feature: Switch; close: () => void }) {
  const input = useRef<HTMLInputElement>(null);
  const [found, setFound] = useState<CustomerMatch[] | null>(null);
  const [shop, setShop] = useState<CustomerMatch | null>(null);
  const [change, setChange] = useState<"SHOP_ON" | "SHOP_OFF">("SHOP_ON");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  if (shop) {
    return (
      <ChangeForm feature={feature} change={change} shop={shop.id} submit="Save" done={`Saved for ${shop.name}.`} close={close}>
        <p className="font-medium">{shopName(shop)}</p>
        <fieldset className="grid">
          <legend className="sr-only">Should they have it?</legend>
          {(["SHOP_ON", "SHOP_OFF"] as const).map((value) => (
            <label key={value} className={CHOICE}>
              <input type="radio" name="wanted" value={value} checked={change === value} onChange={() => setChange(value)} className="accent-primary size-4 shrink-0" />
              {value === "SHOP_ON" ? "They have it" : "They do not have it"}
            </label>
          ))}
        </fieldset>
      </ChangeForm>
    );
  }

  const search = async () => {
    const text = input.current?.value.trim();
    if (!text) return;
    setBusy(true);
    setError(null);
    try {
      const response = await fetch("/ops/customers", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ text }) });
      const body = await response.json();
      if (response.ok) setFound((body as CustomerSearchResult).matches.filter((match) => match.kind === "merchant"));
      else setError(body.error.message);
    } catch {
      setError("We could not search just now. Try again.");
    }
    setBusy(false);
  };
  return (
    <div className="grid gap-4">
      <form
        role="search"
        className="flex items-end gap-2"
        onSubmit={(event) => {
          event.preventDefault();
          void search();
        }}
      >
        <div className="grid min-w-0 flex-1 gap-2">
          <Label htmlFor="shop-search">Shop&apos;s name</Label>
          <Input ref={input} id="shop-search" type="search" autoComplete="off" spellCheck={false} maxLength={200} enterKeyHint="search" className="[&::-webkit-search-cancel-button]:hidden" />
        </div>
        <Button type="submit" aria-disabled={busy}>
          {busy ? <Loader2 className="animate-spin" /> : <Search />} Search
        </Button>
      </form>
      <Refused state={error ? { ok: false, error } : null} />
      <div role="status">
        {found?.length === 0 && <p className="text-muted-foreground text-sm">No shop has that name. Three letters of it are enough.</p>}
        {!!found?.length && (
          <ul aria-label="Shops found" className="divide-y">
            {found.map((match) => (
              <li key={match.id}>
                <button type="button" onClick={() => setShop(match)} className="hover:bg-accent/60 focus-visible:ring-ring/50 min-h-11 w-full rounded-xl px-3 py-2 text-left text-sm font-medium outline-none focus-visible:ring-[3px]">
                  {shopName(match)}
                </button>
              </li>
            ))}
          </ul>
        )}
      </div>
    </div>
  );
}

// A business has a live shop and a test one under the same name.
const shopName = ({ name, mode }: { name: string; mode: string }) => `${name}${mode ? `, ${mode.toLowerCase()}` : ""}`;

function Refused({ state }: { state: ActionResult }) {
  if (!state || state.ok) return null;
  return (
    <Alert variant="destructive">
      <AlertCircle />
      <AlertTitle className="line-clamp-none">{state.error}</AlertTitle>
    </Alert>
  );
}
