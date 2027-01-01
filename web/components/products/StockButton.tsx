"use client";

import { useState, useTransition } from "react";
import { toast } from "sonner";
import { setStock } from "@/app/(till)/till/actions";
import { Loader2, Minus, Plus } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import type { Product } from "@/lib/products/types";
import { reach } from "@/lib/reach";
import { cn } from "@/lib/utils";

const MOST = 1_000_000;

// For whoever stands at the shelf: how many are left, or that it is gone.
export function StockButton({ product: { id, name, stock } }: { product: Product }) {
  const [open, setOpen] = useState(false);
  const [typed, setTyped] = useState("");
  const [saving, start] = useTransition();
  const count = Number(typed || 0);
  const say = (next: number | null) =>
    start(async () => {
      const done = await reach(() => setStock(id, next, stock));
      if (!done?.ok) return void toast.error(done?.error ?? "Something went wrong.");
      toast.success(next === null ? `${name} is no longer counted` : next === 0 ? `${name} is sold out` : `${done.stock} of ${name} left`);
      setOpen(false);
    });
  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        setTyped(stock === null ? "" : String(stock));
        setOpen(next);
      }}
    >
      <DialogTrigger asChild>
        <Button variant="outline" size="sm" className={cn("tabular", stock === 0 && "border-destructive/40 text-destructive")} aria-label={`${name}: ${stock === null ? "not counted" : stock === 0 ? "sold out" : `${stock} left`}. Change`}>
          {stock === null ? "Not counted" : stock === 0 ? "Sold out" : `${stock} left`}
        </Button>
      </DialogTrigger>
      <DialogContent className="sm:max-w-sm">
        <DialogHeader>
          <DialogTitle>How many are left?</DialogTitle>
          <DialogDescription>{name}. Anything sold while you count is taken off by itself.</DialogDescription>
        </DialogHeader>
        <form
          className="grid gap-4"
          onSubmit={(event) => {
            event.preventDefault();
            say(count);
          }}
        >
          <div className="flex items-center gap-3">
            <Button type="button" variant="outline" size="icon" className="size-12" aria-label="One less" disabled={count === 0} onClick={() => setTyped(String(count - 1))}>
              <Minus />
            </Button>
            <Input value={typed} onChange={(event) => setTyped(event.target.value.replace(/\D/g, "").slice(0, 6))} aria-label="How many are left" inputMode="numeric" placeholder="0" autoComplete="off" className="tabular h-14 text-center text-2xl font-semibold" />
            <Button type="button" variant="outline" size="icon" className="size-12" aria-label="One more" disabled={count >= MOST} onClick={() => setTyped(String(count + 1))}>
              <Plus />
            </Button>
          </div>
          <Button type="submit" size="lg" disabled={saving || typed === ""}>
            {saving && <Loader2 className="animate-spin" />} Save
          </Button>
        </form>
        <div className="grid grid-cols-2 gap-2">
          <Button variant="outline" disabled={saving || stock === 0} onClick={() => say(0)}>
            Sold out
          </Button>
          <Button variant="ghost" disabled={saving || stock === null} onClick={() => say(null)}>
            Stop counting
          </Button>
        </div>
      </DialogContent>
    </Dialog>
  );
}
