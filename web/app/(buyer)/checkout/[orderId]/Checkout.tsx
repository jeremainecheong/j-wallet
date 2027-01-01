"use client";

import { AlertCircle, Loader2, RotateCcw, Wallet } from "@/components/icons";
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { RadioGroup } from "@/components/ui/radio-group";
import { Skeleton } from "@/components/ui/skeleton";
import { cn } from "@/lib/utils";
import { useCallback, useEffect, useReducer, useRef, useState } from "react";
import { useOnce } from "@/components/buyer/useOnce";
import type { FundingOption, Order, OrderDiscount } from "@/graphql/checkout";
import type { PaymentLink } from "@/graphql/paymentLinks";
import type { TillSale } from "@/graphql/tillSales";
import { clearAttemptKey, forgetAttempt, markSignedOut, rememberAttempt, rememberedEmail, stayGuest } from "@/lib/buyerSession";
import { noAnswer } from "@/lib/app/unsent";
import { GraphQLRequestError } from "@/lib/graphql";
import { covers, formatMoney, parseMoney, type Money } from "@/lib/money";
import { afterReward, atMost, isZero, plus, usableWith } from "@/lib/rewards";
import { minorToDecimal } from "@/lib/ops/format";
import { CheckoutReward, RewardPreview } from "@/components/rewards/CheckoutReward";
import { DealOffer } from "@/components/deals/DealOffer";
import type { DealShop } from "@/graphql/deals";
import type { OrderReward, RewardOutcome } from "@/graphql/rewards";
import { PaidAhead } from "@/components/buyer/PaidAhead";
import { CodeBox } from "@/components/buyer/CodeBox";
import { SignInCard } from "@/components/buyer/SignInCard";
import type { PaymentMethodPickerHandle } from "@/components/buyer/PaymentMethodPicker";
import { lazily, PartMissing } from "@/components/app/lazily";
import { ShopMark } from "@/components/brand/ShopMark";
import { AmountField, amountProblem } from "./AmountField";
import { approve, changeCode, currencyOf, draftOrder, loadAttempt, loadLink, loadOrder, loadSale, openOrder, openSaleOrder, payAsGuest, payWithPrepaid, saleOrder, type CardChoice, type CodeChange } from "./checkoutData";
import { afterPrepaid, attemptEnded, attemptSucceeded, checkoutReducer, offered, payable, prepaidPart, waysToPay } from "./checkoutState";
import { SaleHeader, SalePaid } from "./Sale";
import { CheckoutSkeleton, FundingOptionRow, isPaymentWindow, OrderSummary, Paid, Payee, PayPanel, Sides, StatusCard, STATUS_LABEL, TILE, TILE_ON } from "./parts";

// Card entry and Stripe load only for a buyer who pays by card.
const cardForm = () => import("@/components/buyer/PaymentMethodPicker");
const PaymentMethodPicker = lazily(() => cardForm().then((m) => m.PaymentMethodPicker), {
  loading: <Skeleton className="h-24 rounded-xl" />,
  missing: PartMissing,
});

// Which shop to ask about deals, before there is an order too.
const dealShop = (orderId: string, link: PaymentLink | null, sale: TillSale | null): DealShop =>
  sale ? { tillSaleCode: sale.code } : link && !orderId ? { paymentLinkCode: link.code } : { orderId };

// Refusals after which the order costs something else than the page says.
const REPRICED = new Set(["REWARD_CHANGED", "PRICE_CHANGED", "CODE_GONE", "PREPAID_CHANGED"]);

const POLL_MS = 1500;
const SLOW_POLL_MS = 5000;
const SLOW_AFTER_MS = 30_000;
const ELSEWHERE_POLL_MS = 2000;

// The page around a checkout that sits on a shop's own website. There it is a guest's, by card; paying from a jwallet
// balance happens in a window of ours, which this one waits for.
export type Around = { busy: (busy: boolean) => void; paid: (order: Order) => void; done: () => void };

// Pays an order, or buys from a payment link. A link has no order until the buyer presses Pay; from then on the page is
// that order's checkout, address included, so a reload picks up where it was. A sale at the counter keeps its own address,
// which is also its receipt; onClosed says it can no longer be paid. email is where an invoice was sent.
export function Checkout({ around, ...props }: ({ orderId: string; email?: string } | { link: PaymentLink } | { sale: TillSale; onClosed: () => void }) & { around?: Around }) {
  // Before anything is asked for.
  useState(() => around && stayGuest());
  const link = "link" in props ? props.link : null;
  const { sale, onClosed } = "sale" in props ? props : { sale: null, onClosed: null };
  const [tip, setTip] = useState(sale?.tip ? Number(sale.tip.amountMinor) : 0);
  // The code on a sale. Any other order brings its own.
  const [saleCode, setSaleCode] = useState<OrderDiscount | null>(sale?.discount ?? null);
  const [coding, setCoding] = useState(false);
  const [orderId, setOrderId] = useState("orderId" in props ? props.orderId : null);
  const [state, dispatch] = useReducer(checkoutReducer, { kind: "loading" });
  // Not signed in: pays by card, and may leave an address for the receipt.
  const [guest, setGuest] = useState(false);
  const [email, setEmail] = useState(("email" in props && props.email) || "");
  // What the buyer typed, for a link where they choose the amount.
  const [typed, setTyped] = useState(() => (link?.suggested ? minorToDecimal(link.suggested.amountMinor, link.suggested.currency) : ""));
  const choosing = !orderId && link?.pricing === "OPEN" ? link : null;
  const card = useRef<PaymentMethodPickerHandle>(null);
  const [cardReady, setCardReady] = useState(false);
  const once = useOnce();
  // A payment went out and no answer came back.
  const unsure = useRef(false);
  const [actionNote, setActionNote] = useState<string | null>(null);
  // The card used by the attempt in flight, so a failure can reselect it, or
  // drop it again when this attempt is what saved it.
  const lastCard = useRef<{ id: string; fresh: boolean } | null>(null);
  // Mutation results may leave the merchant out; keep the name from the first read.
  const [payee, setPayee] = useState<string | null>(null);
  // What the shop gives back, whether to use it now, and what the payment earned.
  const [offer, setOffer] = useState<OrderReward | null>(null);
  const [useIt, setUseIt] = useState(true);
  const [outcome, setOutcome] = useState<RewardOutcome | null>(null);
  // What the buyer paid the shop ahead, and whether it goes first.
  const [credit, setCredit] = useState<Money | null>(null);
  const [useCredit, setUseCredit] = useState(true);
  // What stays on a guest's gift cards after this payment.
  const [kept, setKept] = useState<Money | null>(null);
  const payeeName = useRef<string | null>(null);
  useEffect(() => {
    payeeName.current = payee;
  }, [payee]);
  const [cardPrefs, setCardPrefs] = useState<{ prefer?: string; hide: string[] }>({ hide: [] });
  const cardFailed = useCallback(() => {
    const used = lastCard.current;
    lastCard.current = null;
    if (!used) return;
    if (used.fresh) void cardForm().then((m) => m.discardCard(used.id));
    setCardPrefs((prefs) => ({
      prefer: used.fresh ? "new" : used.id,
      hide: used.fresh ? [...prefs.hide, used.id] : prefs.hide,
    }));
  }, []);

  // Whoever came here to pay from their balance starts with signing in.
  const [small] = useState(isPaymentWindow);
  const askToSignIn = useRef(small);
  useEffect(() => {
    if (state.kind !== "loading") return;
    const controller = new AbortController();
    (async () => {
      const found = sale ? await loadSale(sale, tip, saleCode, controller.signal) : orderId ? await loadOrder(orderId, controller.signal) : link && (await loadLink(link, parseMoney(typed, currencyOf(link)), controller.signal));
      if (!found) return dispatch({ type: "notFound" });
      setGuest(found.guest);
      setEmail((current) => current || rememberedEmail());
      setPayee(found.order.merchantName ?? null);
      setOffer(found.offer);
      setCredit(found.credit);
      dispatch({ type: "loaded", order: found.order, options: waysToPay(found, useCredit), attempt: found.attempt });
      if (askToSignIn.current && found.guest) dispatch({ type: "signIn" });
      askToSignIn.current = false;
    })().catch((error: unknown) => {
      if (controller.signal.aborted) return;
      if (error instanceof GraphQLRequestError && error.code === "NOT_FOUND") dispatch({ type: "notFound" });
      else dispatch({ type: "loadFailed", message: error instanceof Error ? error.message : "Something went wrong." });
    });
    return () => controller.abort();
    // typed, tip, saleCode and useCredit only matter when the page (re)loads.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [state.kind, orderId, link, sale]);

  // Follow a card attempt until it settles. The browser never decides the
  // outcome: jwallet's record (fed by Stripe) does.
  const processingId = state.kind === "processing" ? state.attempt.id : null;
  const slow = state.kind === "processing" && state.slow;
  useEffect(() => {
    if (!processingId || !orderId) return;
    let stopped = false;
    let timer: ReturnType<typeof setTimeout>;
    const startedAt = Date.now();
    const actedOn = new Set<string>();
    const poll = async () => {
      try {
        const attempt = await loadAttempt(orderId, processingId);
        if (stopped || !attempt) return;
        dispatch({ type: "attemptUpdated", attempt });
        if (attemptEnded(attempt)) {
          // One that went through is what shows the payer what it earned (EarnedByCard), also after a reload.
          if (!attemptSucceeded(attempt)) {
            forgetAttempt(orderId);
            cardFailed();
          }
          return;
        }
        if (attempt.status === "REQUIRES_ACTION" && attempt.clientSecret && !actedOn.has(attempt.clientSecret)) {
          const { handleCardAction } = await import("@/components/buyer/CardEntry");
          actedOn.add(attempt.clientSecret);
          const shown = await handleCardAction(attempt.clientSecret, {
            amount: attempt.amount,
            payee: payeeName.current ?? "the merchant",
          });
          setActionNote(shown ? null : "Your bank needs to confirm this payment. Reload this page to try again.");
        }
      } catch {
        // Keep polling: a failed read says nothing about the payment.
      }
      if (stopped) return;
      if (Date.now() - startedAt > SLOW_AFTER_MS) dispatch({ type: "slow" });
      timer = setTimeout(poll, Date.now() - startedAt > SLOW_AFTER_MS ? SLOW_POLL_MS : POLL_MS);
    };
    timer = setTimeout(poll, POLL_MS);
    return () => {
      stopped = true;
      clearTimeout(timer);
    };
  }, [processingId, orderId, cardFailed]);

  // A link where the buyer types the amount can use no more than that.
  const price = state.kind === "ready" || state.kind === "paying" ? state.order.amount : null;
  const prepaid = price && useCredit ? prepaidPart(price, credit) : null;
  const left = price && afterPrepaid(price, prepaid);
  const reprice = (amount: Money, use = useCredit) => {
    const part = use ? prepaidPart(amount, credit) : null;
    dispatch({ type: "repriced", amount, prepaid: part, reward: offer && atMost(offer.usable, afterPrepaid(amount, part)) });
  };
  const selected = state.kind === "ready" || state.kind === "paying" ? state.selected : null;
  // What the reward can cover with the way of paying that is picked.
  const usable = left && usableWith(selected, offer?.usable ?? null, left);
  // Without it the balance may not be enough, and then there is nothing to choose.
  const balance = state.kind === "ready" || state.kind === "paying" ? state.options.find((option) => option.kind === "WALLET")?.available : null;
  const optional = selected !== "WALLET" || Boolean(left && balance && covers(balance, left));
  const reward = useIt || !optional ? usable : null;
  // The order to pay or put a code on, made now if there is none yet.
  const drafted = useRef<{ price: string; order: Order } | null>(null);
  const open = useCallback(
    async (order: Order): ReturnType<typeof openOrder> => {
      if (sale) return openSaleOrder(sale, tip);
      if (orderId || !link) return { order };
      const price = order.amount.amountMinor;
      if (drafted.current?.price === price) return drafted.current;
      const opened = await openOrder(link, order.amount);
      if ("order" in opened) drafted.current = { price, order: opened.order };
      return opened;
    },
    [sale, tip, orderId, link],
  );
  // From here on the page is this order's.
  const settleOn = useCallback(
    (order: Order) => {
      setOrderId(order.id);
      if (link && !around) window.history.replaceState(null, "", `/checkout/${order.id}`);
    },
    [link, around],
  );
  // What the order costs now and how it can be paid.
  const reread = useCallback(
    async (order: Order, spend = useCredit) => {
      const fresh = sale ? await loadSale(sale, tip, order.discount ?? null) : await loadOrder(order.id);
      if (sale) setSaleCode(order.discount ?? null);
      if (!fresh) return null;
      setOffer(fresh.offer);
      setCredit(fresh.credit);
      return { order: fresh.order, options: waysToPay(fresh, spend) };
    },
    [sale, tip, useCredit],
  );
  const setCode = async (change: CodeChange): Promise<string | null> => {
    if (state.kind !== "ready") return null;
    setCoding(true);
    try {
      const opened = await open(state.order);
      if ("error" in opened) return opened.error.message;
      const changed = await changeCode(opened.order.id, change);
      if ("error" in changed) return changed.error.message;
      // Another price is another request, so an earlier attempt must not be repeated for it.
      clearAttemptKey(opened.order.id);
      settleOn(changed.order);
      // Whoever types a gift card wants to use it.
      if (changed.giftCard) setUseCredit(true);
      const fresh = await reread(changed.order, changed.giftCard || useCredit);
      if (fresh) dispatch({ type: "discounted", order: fresh.order, options: fresh.options });
      return null;
    } catch {
      return "That did not go through. Check your connection and try again.";
    } finally {
      setCoding(false);
    }
  };
  const pay = useCallback(async () => {
    if (state.kind !== "ready" || !state.selected || !left) return;
    const fundingKind = state.selected;
    // Nothing left for a balance or a card.
    const covered = prepaid !== null && isZero(left);
    const option = state.options.find((o) => o.kind === fundingKind);
    let order = state.order;
    const named = (answer: Order) => {
      const taxed = { ...answer, taxes: answer.taxes ?? state.order.taxes, taxNumber: answer.taxNumber ?? state.order.taxNumber };
      return sale ? saleOrder(sale, tip, answer.discount ?? null, taxed) : taxed;
    };
    setKept(guest && credit && prepaid ? afterReward(credit, prepaid) : null);
    dispatch({ type: "submit" });
    let choice: CardChoice | null = null;
    if (fundingKind !== "WALLET" && !covered) {
      const picked = await card.current?.choice().catch((error: unknown) => ({
        error: error instanceof Error ? error.message : "Could not use this card.",
      }));
      if (!picked || "error" in picked) {
        dispatch({ type: "rejected", error: { code: "INVALID", message: picked?.error ?? "Card entry is not ready." } });
        return;
      }
      choice = "savedPaymentMethodId" in picked ? { savedPaymentMethodId: picked.savedPaymentMethodId } : picked;
      lastCard.current =
        "savedPaymentMethodId" in picked ? { id: picked.savedPaymentMethodId, fresh: Boolean(picked.fresh) } : { id: "new", fresh: false };
    }
    try {
      if (sale || (!orderId && link)) {
        const opened = await open(order);
        if ("error" in opened) {
          if (opened.error.code === "NOT_PAYABLE") onClosed?.();
          cardFailed();
          dispatch({ type: "rejected", error: opened.error });
          return;
        }
        // Charge what the page showed, whatever the order says now.
        order = { ...opened.order, amount: order.amount };
        settleOn(order);
      }
      const paid = covered
        ? await payWithPrepaid(order, guest ? email : "")
        : guest && choice && "stripePaymentMethodId" in choice
          ? await payAsGuest(order, left, choice.stripePaymentMethodId, email)
          : await approve(order, left, prepaid !== null, fundingKind, choice, option?.walletAmount ?? null, reward);
      const [error] = paid.errors;
      unsure.current = error?.code === "RETRY";
      if (error || !paid.order) {
        // A definite refusal: nothing was charged, so the next attempt gets a new key.
        if (error?.code !== "RETRY") {
          clearAttemptKey(order.id);
          cardFailed();
        }
        dispatch({
          type: "rejected",
          error: error ?? { code: "INTERNAL", message: "Payment was not completed." },
          order: paid.order ? named(paid.order) : order,
        });
        // Show what it costs now, so the next try is for a price the buyer has seen.
        if (error && REPRICED.has(error.code)) {
          const fresh = await reread(paid.order ?? order).catch(() => null);
          if (fresh) dispatch({ type: "refreshed", order: fresh.order, options: fresh.options });
        }
        return;
      }
      clearAttemptKey(order.id);
      if (paid.paymentAttempt) {
        rememberAttempt(order.id, { id: paid.paymentAttempt.id, guestToken: paid.guestToken ?? undefined });
        dispatch({ type: "attemptStarted", order: named(paid.order), attempt: paid.paymentAttempt, plan: paid.fundingPlan });
      } else if (paid.payment) {
        setOutcome(paid.reward ?? null);
        dispatch({ type: "approved", order: named(paid.order), payment: paid.payment });
      }
    } catch (error) {
      if (error instanceof GraphQLRequestError && error.code === "UNAUTHENTICATED") markSignedOut();
      // Unless it never left this phone, the outcome is unknown. Keep the key
      // so a retry replays the same attempt instead of paying twice.
      const told = noAnswer(error, unsure.current);
      unsure.current = told.unsure;
      dispatch({ type: "rejected", error: { code: told.unsure ? "RETRY" : "OFFLINE", message: told.message }, order });
    }
  }, [state, orderId, link, sale, tip, open, settleOn, reread, onClosed, guest, email, cardFailed, reward, prepaid, credit, left]);

  const busy = state.kind === "paying" || (state.kind === "processing" && !state.slow);
  useEffect(() => around?.busy(busy), [around, busy]);
  const paidOrder = state.kind === "paid" ? state.order : null;
  useEffect(() => {
    if (paidOrder) around?.paid(paidOrder);
  }, [around, paidOrder]);

  // Paying from a balance, in a window of our own. It opens on the click itself, or a browser would block it, and gets its
  // address once there is an order.
  const [elsewhere, setElsewhere] = useState(false);
  const [opening, setOpening] = useState(false);
  const payElsewhere = async () => {
    if (state.kind !== "ready") return;
    const tall = Math.min(window.screen.availHeight, 860);
    const other = window.open("", "_blank", `popup,width=480,height=${tall}`);
    let id = orderId;
    if (!id && link) {
      setOpening(true);
      const opened = await open(state.order).catch(() => ({ error: { code: "NETWORK", message: "Could not reach jwallet. Check your connection and try again." } }));
      setOpening(false);
      if ("error" in opened) {
        other?.close();
        return dispatch({ type: "opened", error: opened.error });
      }
      id = opened.order.id;
      settleOn(opened.order);
      dispatch({ type: "opened", order: { ...opened.order, amount: state.order.amount } });
    }
    other?.location.replace(`/checkout/${id}?window=1`);
    setElsewhere(true);
  };
  const watching = elsewhere && state.kind === "ready" ? orderId : null;
  useEffect(() => {
    if (!watching) return;
    const timer = setInterval(() => {
      loadOrder(watching)
        .then((found) => found?.order.status === "COMPLETED" && dispatch({ type: "refreshed", order: found.order, options: found.options }))
        .catch(() => {}); // the next look may get through
    }, ELSEWHERE_POLL_MS);
    return () => clearInterval(timer);
  }, [watching]);

  // Back online after a payment without an answer: look the order up instead of leaving the buyer to guess.
  const waiting = state.kind === "ready" && state.error?.code === "RETRY" && orderId !== null;
  useEffect(() => {
    if (!waiting) return;
    const look = () => dispatch({ type: "reload" });
    window.addEventListener("online", look);
    return () => window.removeEventListener("online", look);
  }, [waiting]);

  // The sign-in form is gone once it worked: carry on from the name of the shop being paid.
  const arrived = useRef(false);
  useEffect(() => {
    if (state.kind !== "ready" || !arrived.current) return;
    arrived.current = false;
    document.getElementById("checkout-title")?.focus({ preventScroll: true });
  }, [state.kind]);

  // A refusal can land under the pinned Pay bar on a phone: bring it into view.
  const failure = state.kind === "ready" ? state.error : null;
  useEffect(() => {
    if (!failure) return;
    const message = document.getElementById("checkout-error");
    message?.scrollIntoView({ block: "center", behavior: "smooth" });
    // The button that had focus was replaced while the card was charged, so carry on from what went wrong. A field
    // that asked for a correction keeps its focus.
    if (document.activeElement === document.body) message?.focus({ preventScroll: true });
  }, [failure]);

  const shop = ("order" in state ? state.order.merchantName : null) ?? payee;
  switch (state.kind) {
    case "loading":
      return <CheckoutSkeleton payee={sale ? <Payee name={sale.merchantName} order={saleOrder(sale, tip, saleCode)} /> : link && !orderId ? <Payee name={link.merchantName} order={draftOrder(link, null)} /> : undefined} />;
    case "signIn":
      return (
        <Sides panel={<PayPanel testId="order-preview" name={shop} order={state.order} strip={offer?.shop.program && <RewardPreview name={shop} program={offer.shop.program} paying={state.order.amount} />} />}>
          <SignInCard
            plain
            title="Sign in to pay"
            onSignedIn={() => {
              arrived.current = true;
              dispatch({ type: "reload" });
            }}
          />
          <Button variant="ghost" size="lg" className="mt-3 w-full" onClick={() => dispatch({ type: "reload" })}>
            Pay by card without signing in
          </Button>
        </Sides>
      );
    case "notFound":
      return (
        <StatusCard art="receipt" title="Order not found">
          Check the link from the merchant, or ask them for a new one.
        </StatusCard>
      );
    case "loadFailed":
      return (
        <StatusCard
          art="receipt"
          title="Could not load this order"
          role="alert"
          action={
            <Button variant="outline" onClick={() => dispatch({ type: "reload" })}>
              <RotateCcw /> Try again
            </Button>
          }
        >
          {state.message}
        </StatusCard>
      );
    case "processing":
      return (
        <Sides panel={<PayPanel name={shop} order={state.order} />}>
          <div aria-live="polite" className="flex flex-col items-center py-6 text-center @3xl:py-24">
            <span className="coin-turn mb-6 block">
              <ShopMark name={shop} className="size-22 text-4xl" />
            </span>
            <h2 className="font-display text-3xl text-balance">{state.attempt.status === "REQUIRES_ACTION" ? "Confirm with your bank" : "Processing your card"}</h2>
            <p className="text-muted-foreground mt-2.5 max-w-xs text-pretty">
              {actionNote ??
                (slow
                  ? "This is taking longer than usual. Your card will not be charged twice; you can leave this page and come back."
                  : "This usually takes a few seconds.")}
            </p>
          </div>
        </Sides>
      );
    case "paid":
      if (sale) return <SalePaid sale={sale} guest={guest ? { email: email.trim() } : null} offer={offer} outcome={outcome} />;
      return (
        <Paid
          name={shop ?? "this shop"}
          order={state.order}
          payment={state.payment}
          attempt={state.attempt}
          plan={state.plan ?? null}
          guest={guest ? { email: email.trim() } : null}
          offer={offer}
          outcome={outcome}
          kept={kept}
          onDone={around?.done}
        />
      );
    case "ready":
    case "paying": {
      const busy = state.kind === "paying" || opening;
      const problem = choosing && amountProblem(choosing, typed);
      const rest = afterPrepaid(state.order.amount, prepaid);
      const covered = prepaid !== null && isZero(rest);
      const chosen = covered || state.selected === "WALLET" || (state.selected !== null && cardReady);
      const canPay = payable(state.order) && state.selected !== null && chosen && !problem && !coding;
      const ahead = credit && prepaidPart(state.order.amount, credit);
      const due = reward ? afterReward(rest, reward) : rest;
      // Its row says what the balance would hold afterwards, also while another way is picked.
      const fromBalance = useIt ? usableWith("WALLET", offer?.usable ?? null, rest) : null;
      const balancePays = selected === "WALLET" ? due : fromBalance ? afterReward(rest, fromBalance) : rest;
      const open = payable(state.order);
      const program = offer?.shop.program;
      return (
        <Sides
          panel={
            <PayPanel
              name={shop}
              order={state.order}
              description={link?.description}
              due={due}
              prepaid={prepaid}
              byCard={guest}
              reward={reward}
              below={
                open &&
                !elsewhere &&
                !state.order.invoiceId &&
                !state.order.prepaidKind && (
                  <CodeBox discount={state.order.discount ?? null} disabled={busy || coding || Boolean(problem)} onApply={(code) => setCode({ add: code })} onRemove={() => setCode({ remove: "discount" })} />
                )
              }
              strip={
                !open ? null : guest ? (
                  program && <RewardPreview name={shop} program={program} paying={due} />
                ) : (
                  offer &&
                  !problem &&
                  !(covered && !isZero(offer.usable)) && (
                    <CheckoutReward
                      offer={offer}
                      paying={prepaid ? plus(due, prepaid) : due}
                      usable={usable}
                      using={reward !== null}
                      onUse={
                        optional
                          ? (use) => {
                              // A different price is a different request. Paying twice is still impossible: the order takes one payment.
                              if (orderId) clearAttemptKey(orderId);
                              setUseIt(use);
                            }
                          : undefined
                      }
                      disabled={busy}
                    />
                  )
                )
              }
            >
            {sale ? (
              <SaleHeader
                sale={sale}
                amount={due}
                prepaid={prepaid}
                byCard={guest}
                reward={reward}
                discount={state.order.discount ?? null}
                taxes={(state.order.discount && state.order.taxes) || sale.taxes}
                tip={tip}
                disabled={busy || coding}
                onTip={(next) => {
                  setTip(next);
                  reprice(saleOrder(sale, next, saleCode).amount);
                }}
              />
            ) : choosing ? (
              <AmountField
                link={choosing}
                value={typed}
                disabled={busy}
                onChange={(value) => {
                  setTyped(value);
                  const currency = currencyOf(choosing);
                  reprice(parseMoney(value, currency) ?? { amountMinor: "0", currency });
                }}
              />
            ) : null}
            </PayPanel>
          }
        >
          {open && elsewhere ? (
            <div role="status" className="grid justify-items-center gap-3 py-6 text-center">
              <Loader2 className="size-7 animate-spin" aria-hidden />
              <h2 className="font-display text-2xl">Finish in the jwallet window</h2>
              <p className="text-muted-foreground max-w-xs text-pretty">
                This page moves on by itself once you have paid.{" "}
                <a href={`/checkout/${orderId}?window=1`} target="_blank" className="text-foreground underline underline-offset-4">
                  Open the window again
                </a>
              </p>
              <Button type="button" variant="outline" className="mt-3 w-full" onClick={() => setElsewhere(false)}>
                Pay by card here instead
              </Button>
            </div>
          ) : open ? (
            <form
              id="checkout-form"
              className="space-y-5"
              onSubmit={(event) => {
                event.preventDefault();
                once(pay);
              }}
            >
              {covered ? null : guest ? (
                <div role="group" aria-labelledby="ways">
                  <h2 id="ways" className={HEADING}>
                    {around ? "Pay by card" : "How would you like to pay?"}
                  </h2>
                  {!around && (
                    <div className="mt-5 grid grid-cols-2 gap-3 big-text:grid-cols-1">
                      <span aria-current className={cn(TILE, TILE_ON)}>
                        <span className="font-semibold">Card</span>
                        <span className="text-muted-foreground text-sm">No account needed</span>
                      </span>
                      <button type="button" disabled={busy} className={cn(TILE, "hover:bg-muted focus-visible:ring-ring/50 outline-none focus-visible:ring-[3px]")} onClick={() => dispatch({ type: "signIn" })}>
                        <span className="font-semibold">jwallet balance</span>
                        <span className="text-sm underline underline-offset-4">Sign in</span>
                      </button>
                    </div>
                  )}
                </div>
              ) : reward && isZero(due) ? (
                <div>
                  <h2 className={HEADING}>Nothing to pay</h2>
                  <p className="text-muted-foreground mt-2">Your reward covers all of it.</p>
                </div>
              ) : (
                <fieldset disabled={busy} className="@container min-w-0">
                  <legend className={cn(HEADING, "mb-5")}>How would you like to pay?</legend>
                  <RadioGroup
                    value={state.selected ?? ""}
                    onValueChange={(value) => dispatch({ type: "select", kind: value as FundingOption["kind"] })}
                    className="grid grid-cols-2 gap-3 *:last:odd:col-span-2 big-text:grid-cols-1"
                  >
                    {offered(state.options).map((option) => (
                      <FundingOptionRow key={option.kind} option={option} amount={balancePays} checked={state.selected === option.kind} />
                    ))}
                  </RadioGroup>
                </fieldset>
              )}
              {credit && ahead && !problem && (
                <PaidAhead
                  credit={credit}
                  covers={ahead}
                  using={useCredit}
                  disabled={busy || coding}
                  onRemove={guest ? () => void setCode({ remove: "giftCards" }) : undefined}
                  onUse={(use) => {
                    // As with a reward: another price is another request.
                    if (orderId) clearAttemptKey(orderId);
                    setUseCredit(use);
                    reprice(state.order.amount, use);
                  }}
                />
              )}
              {!covered && (state.selected === "CARD" || state.selected === "SPLIT") && (
                <PaymentMethodPicker ref={card} disabled={busy} guest={guest} prefer={cardPrefs.prefer} hide={cardPrefs.hide} onReady={setCardReady} />
              )}
              {guest && (
                <div className="space-y-2">
                  <Label htmlFor="receipt-email">Email for your receipt (optional)</Label>
                  <Input
                    id="receipt-email"
                    type="email"
                    inputMode="email"
                    autoComplete="email"
                    value={email}
                    disabled={busy}
                    onChange={(event) => setEmail(event.target.value)}
                    placeholder="you@example.com"
                    className="h-12"
                  />
                </div>
              )}
              {state.kind === "ready" && state.error && (
                <Alert variant="destructive" id="checkout-error" tabIndex={-1} className="outline-none">
                  <AlertCircle />
                  <AlertTitle>{state.error.code === "RETRY" ? "We could not confirm the payment" : "Payment not completed"}</AlertTitle>
                  <AlertDescription>
                    {state.error.message}
                    {state.error.code === "SIGN_IN_TO_PAY" && guest && (
                      <Button type="button" className="mt-3" onClick={() => dispatch({ type: "signIn" })}>
                        Sign in to pay
                      </Button>
                    )}
                  </AlertDescription>
                </Alert>
              )}
            </form>
          ) : (
            <div className="space-y-6">
              <OrderSummary order={state.order} />
              <Alert>
                <AlertCircle />
                <AlertTitle>This order cannot be paid here</AlertTitle>
                <AlertDescription>It is {STATUS_LABEL[state.order.status].toLowerCase()}.</AlertDescription>
              </Alert>
            </div>
          )}
          {open && !elsewhere && (
            <div className="pay-bar bg-background sticky bottom-0 z-10 -mx-4 flex flex-col gap-2.5 px-4 pt-5 pb-[max(1rem,env(safe-area-inset-bottom))] sm:static sm:mx-0 sm:px-0 sm:pb-0">
              <Button form="checkout-form" type="submit" size="xl" className="cursor-card w-full" disabled={busy || !canPay} aria-busy={busy}>
                {busy && <Loader2 className="animate-spin" />}
                {state.kind === "paying" ? "Paying…" : problem ? "Pay" : covered ? (guest ? "Pay with your gift card" : "Pay with what you paid ahead") : isZero(due) ? "Get it free" : `Pay ${formatMoney(due)}`}
              </Button>
              {around && (
                <Button type="button" variant="outline" size="lg" className="w-full" disabled={busy || Boolean(problem)} onClick={() => void payElsewhere()}>
                  <Wallet /> Pay with your jwallet balance
                </Button>
              )}
              {link?.remaining != null && !orderId && (
                <p className="text-center font-medium">{link.remaining === 1 ? "Only one left" : `${link.remaining} left`}</p>
              )}
              <p className="text-muted-foreground text-center text-sm">Sandbox payment. No real money moves.</p>
            </div>
          )}
          {open && !guest && !around && !small && !problem && !covered && !isZero(due) && (useCredit || !ahead) && (
            <div className="mt-7">
              <DealOffer
                shop={dealShop(state.order.id, link, sale)}
                name={shop ?? "this shop"}
                short={ahead && credit ? afterReward(state.order.amount, credit) : state.order.amount}
                disabled={busy || coding}
              />
            </div>
          )}
        </Sides>
      );
    }
  }
}

const HEADING = "font-display text-[1.7rem] leading-[1.02]";
