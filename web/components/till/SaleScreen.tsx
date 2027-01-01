"use client";

import { useEffect, useEffectEvent, useRef, useState } from "react";
import { ArtIcon } from "@/components/art-icons";
import { AlertCircle, Award, Check, ExternalLink, Loader2 } from "@/components/icons";
import { QrImage } from "@/components/links/QrImage";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { restMoney } from "@/lib/merchant/format";
import { qrFor } from "@/lib/qr";
import { TillError, tillFetch } from "@/lib/till/browser";
import { chime } from "@/lib/till/chime";
import { follow, settled } from "@/lib/till/follow";
import { useOnline } from "@/lib/till/store";
import { rewardText } from "@/lib/till/sale";
import { taxName } from "@/lib/taxText";
import { taxOnTop, type Sale } from "@/lib/till/types";
import { useScreenAwake } from "@/lib/till/useScreenAwake";

type Props = {
  shop: string;
  name: string;
  sale: Sale;
  test: boolean;
  onSale: (sale: Sale) => void;
  // Back to the same items, or on to the next customer.
  onBack: () => void;
  onNext: () => void;
};

export const saleAddress = (sale: Sale) => window.location.origin + new URL(sale.url).pathname;

// One sale from the code to the answer. The till itself never decides that a sale is paid: it shows what jwallet says, or,
// without a connection, checks the number that only a paying customer has seen.
export function SaleScreen({ shop, name, sale, test, onSale, onBack, onNext }: Props) {
  const [reached, setReached] = useState(true);
  const [checked, setChecked] = useState(false);
  const online = useOnline() && reached;
  const paid = sale.status === "paid" || checked;

  const heard = useEffectEvent((next: Sale) => {
    if (next.status === "paid" && !paid) chime();
    onSale(next);
  });
  useEffect(() => {
    if (settled(sale.status) && sale.status !== "expired") return;
    const watch = follow({ read: () => tillFetch<Sale>(shop, `/sales/${sale.id}`), onSale: heard, onReach: setReached });
    const look = () => document.visibilityState === "visible" && watch.now();
    document.addEventListener("visibilitychange", look);
    window.addEventListener("online", look);
    return () => {
      watch.stop();
      document.removeEventListener("visibilitychange", look);
      window.removeEventListener("online", look);
    };
    // The watch runs for as long as this sale is on screen, whatever it answers on the way.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [shop, sale.id]);
  useScreenAwake(!paid && !settled(sale.status));

  if (paid) return <PaidScreen sale={sale} checked={checked && sale.status !== "paid"} onNext={onNext} />;
  if (settled(sale.status)) {
    return (
      <Ended
        title={sale.status === "expired" ? "The code ran out" : "Sale cancelled"}
        text="Nobody was charged. The items are still here if the customer wants to pay."
        onBack={onBack}
        onNext={onNext}
      />
    );
  }
  return <Showing {...{ shop, name, sale, test, online, onSale, onBack }} onChecked={() => setChecked(true)} />;
}

const STATUS = {
  waiting: ["Ready to scan", "The customer points their phone's camera or their jwallet here."],
  opened: ["The customer has it open", "Waiting for them to pay."],
  paying: ["Payment on its way", "Wait for the tick before you hand anything over."],
} as const;

function Showing({
  shop,
  name,
  sale,
  test,
  online,
  onSale,
  onBack,
  onChecked,
}: Omit<Props, "onNext"> & { online: boolean; onChecked: () => void }) {
  const [cancelling, setCancelling] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [title, text] = STATUS[sale.status as keyof typeof STATUS] ?? STATUS.waiting;
  const address = saleAddress(sale);

  const cancel = async () => {
    setCancelling(true);
    setProblem(null);
    try {
      onSale(await tillFetch<Sale>(shop, `/sales/${sale.id}/cancel`, { method: "POST" }));
      onBack();
    } catch (error) {
      const { message, unreachable } = error instanceof TillError ? error : new TillError("Something went wrong.", "unknown");
      setProblem(unreachable ? "No connection, so the sale could not be cancelled. The customer may still pay with this code." : message);
      setCancelling(false);
    }
  };

  return (
    <section aria-label={`Payment for ${name}`} className="dark bg-navy grid flex-1 items-center gap-8 p-4 md:p-8 lg:grid-cols-[minmax(0,34rem)_minmax(0,25rem)] lg:justify-center lg:gap-20">
      <div className="view-in mx-auto w-full max-w-[min(34rem,66dvh)] overflow-hidden rounded-[1.75rem] bg-[#fff] p-2 md:p-4">
        <QrImage qr={qrFor(address)} label={`Code to pay ${restMoney(sale.subtotal, sale.currency)} to ${name}`} />
      </div>
      <div className="mx-auto w-full max-w-md space-y-6">
        <div className="max-lg:text-center">
          <p className="text-muted-foreground mb-2 text-lg">{name}</p>
          <h1 className="tabular big-text:text-[14vw] text-7xl leading-none font-semibold tracking-[-0.045em] lg:text-[6.25rem]">{restMoney(sale.subtotal, sale.currency)}</h1>
          <div role="status" className="mt-5">
            <p className="flex items-center gap-2.5 text-lg font-medium max-lg:justify-center">
              {online ? (
                sale.status === "waiting" ? (
                  <span className="size-3 animate-pulse rounded-full bg-[#f7e8ae] motion-reduce:animate-none" aria-hidden />
                ) : (
                  <Loader2 className="size-5 animate-spin" aria-hidden />
                )
              ) : (
                <AlertCircle className="text-destructive size-5" aria-hidden />
              )}
              {online ? title : "No connection"}
            </p>
            <p className="text-muted-foreground mt-1 text-pretty">{online ? text : "The till cannot see whether this is paid. Do not hand anything over yet."}</p>
          </div>
        </div>
        {!online && <NumberCheck confirmation={sale.confirmation} onChecked={onChecked} />}
        {problem && (
          <Alert variant="destructive">
            <AlertCircle />
            <AlertDescription>{problem}</AlertDescription>
          </Alert>
        )}
        <ul className="text-muted-foreground space-y-1.5 border-t pt-4 text-sm max-lg:hidden">
          {sale.lines.map((line, i) => (
            <li key={i} className="flex justify-between gap-4">
              <span className="min-w-0 truncate">
                {line.quantity > 1 && `${line.quantity} × `}
                {line.name}
                {line.detail && `, ${line.detail}`}
              </span>
              <span className="tabular">{restMoney(line.price * line.quantity, sale.currency)}</span>
            </li>
          ))}
          {sale.tax_added && (
            <li className="flex justify-between gap-4">
              <span className="min-w-0 truncate">{taxName(sale.taxes ?? [])}</span>
              <span className="tabular">{restMoney(taxOnTop(sale), sale.currency)}</span>
            </li>
          )}
          {sale.discount > 0 && (
            <li className="text-foreground flex justify-between gap-4 font-medium">
              <span>Code</span>
              <span className="tabular">−{restMoney(sale.discount, sale.currency)}</span>
            </li>
          )}
        </ul>
        <div className="flex flex-wrap gap-3 max-lg:justify-center">
          <Button variant="outline" size="lg" disabled={cancelling || sale.status === "paying"} onClick={cancel}>
            {cancelling && <Loader2 className="animate-spin" />}
            Cancel sale
          </Button>
          {test && (
            <Button asChild variant="ghost" size="lg">
              <a href={address} target="_blank" rel="noreferrer">
                <ExternalLink /> Open the customer&apos;s page
              </a>
            </Button>
          )}
        </div>
      </div>
    </section>
  );
}

const TRIES = 3;

// The customer's phone shows a number only once the payment went through, and the till knew it from the start.
function NumberCheck({ confirmation, onChecked }: { confirmation: string; onChecked: () => void }) {
  const [typed, setTyped] = useState("");
  const [wrong, setWrong] = useState(0);
  if (wrong >= TRIES) {
    return (
      <Alert variant="destructive">
        <AlertCircle />
        <AlertTitle>Those numbers are not from this sale</AlertTitle>
        <AlertDescription>Keep the goods until the till is connected again and shows the tick.</AlertDescription>
      </Alert>
    );
  }
  return (
    <form
      className="bg-muted grid gap-3 rounded-3xl p-5"
      onSubmit={(event) => {
        event.preventDefault();
        if (typed === confirmation) return onChecked();
        setWrong(wrong + 1);
        setTyped("");
      }}
    >
      <Label htmlFor="till-number" className="leading-snug">
        Does the customer&apos;s phone say Paid? Type the four numbers it shows.
      </Label>
      <div className="big-text:flex-col flex gap-2">
        <Input
          id="till-number"
          value={typed}
          onChange={(event) => setTyped(event.target.value.replace(/\D/g, "").slice(0, 4))}
          inputMode="numeric"
          autoComplete="off"
          aria-invalid={wrong > 0}
          aria-describedby={wrong > 0 ? "till-number-wrong" : undefined}
          className="bg-background tabular h-12 text-center text-xl tracking-[0.4em]"
        />
        <Button type="submit" size="lg" className="h-12" disabled={typed.length < 4}>
          Check
        </Button>
      </div>
      {wrong > 0 && (
        <p id="till-number-wrong" role="alert" className="text-destructive text-sm">
          That is not the number for this sale. {TRIES - wrong === 1 ? "One try left." : `${TRIES - wrong} tries left.`}
        </p>
      )}
    </form>
  );
}

function PaidScreen({ sale, checked, onNext }: { sale: Sale; checked: boolean; onNext: () => void }) {
  const next = useRef<HTMLButtonElement>(null);
  useEffect(() => next.current?.focus({ preventScroll: true }), []);
  const reward = rewardText(sale);
  const amount = sale.status === "paid" ? sale.total : sale.subtotal;
  return (
    <section className="bg-paid flex flex-1 flex-col items-center justify-center gap-8 p-6 text-center" aria-live="assertive">
      <span className="pop-in grid size-28 place-items-center rounded-full bg-[#006b3c] text-[#fff] md:size-33">
        <Check className="size-14 md:size-17" aria-hidden />
      </span>
      <div>
        <h1 className="font-display text-4xl">Paid</h1>
        <p className="tabular big-text:text-[14vw] mt-3 text-7xl leading-none font-semibold tracking-[-0.045em] md:text-[8.25rem]">{restMoney(amount, sale.currency)}</p>
        <p className="text-muted-foreground mt-4 text-pretty">
          {checked
            ? "Confirmed by the number on the customer's phone. The sale shows in your list once the till is connected again."
            : (sale.tip ?? 0) > 0
              ? `Includes a ${restMoney(sale.tip ?? 0, sale.currency)} tip.`
              : "You can hand it over."}
        </p>
        {reward && (
          <p className="mt-3 flex items-center justify-center gap-2 text-pretty" data-testid="till-reward">
            <Award className="size-5 shrink-0" aria-hidden /> {reward}
          </p>
        )}
      </div>
      <p className="text-muted-foreground text-sm">
        Number on their phone <span className="tabular text-foreground ml-1.5 text-lg font-semibold tracking-[0.2em]">{sale.confirmation}</span>
      </p>
      <Button ref={next} size="xl" className="h-14 w-full max-w-sm text-lg" onClick={onNext}>
        Next customer
      </Button>
    </section>
  );
}

function Ended({ title, text, onBack, onNext }: { title: string; text: string; onBack: () => void; onNext: () => void }) {
  return (
    <section role="status" className="flex flex-1 flex-col items-center justify-center p-6 text-center">
      <ArtIcon name="receipt" className="mb-4 size-28" />
      <h1 className="font-display text-3xl">{title}</h1>
      <p className="text-muted-foreground mt-2 max-w-sm text-pretty">{text}</p>
      <div className="mt-6 flex flex-wrap justify-center gap-3">
        <Button size="lg" onClick={onBack}>
          Back to the items
        </Button>
        <Button size="lg" variant="outline" onClick={onNext}>
          Next customer
        </Button>
      </div>
    </section>
  );
}
