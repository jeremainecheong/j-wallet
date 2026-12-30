"""The client and its resources, one method per API operation."""

from __future__ import annotations

from collections.abc import Iterator, Sequence
from typing import Any, Literal, cast

from . import types as t
from ._http import HttpClient, pages, segment


class JWallet:
    """Use it on your server only: the API key must never reach a browser.

    ``api_key`` defaults to JWALLET_API_KEY and ``base_url`` to JWALLET_BASE_URL, then the local sandbox. A lost
    connection, a 429 or a 5xx is retried ``max_retries`` times. ``timeout`` is seconds per attempt. Safe to share
    between threads.
    """

    def __init__(
        self,
        api_key: str | None = None,
        *,
        base_url: str | None = None,
        api_version: str | None = None,
        max_retries: int = 2,
        timeout: float = 30.0,
    ) -> None:
        http = HttpClient(api_key, base_url, api_version, max_retries, timeout)
        self.orders = Orders(http)
        self.payment_links = PaymentLinks(http)
        self.subscription_plans = SubscriptionPlans(http)
        self.subscriptions = Subscriptions(http)
        self.invoices = Invoices(http)
        self.refunds = Refunds(http)
        self.balance = Balance(http)
        self.holds = Holds(http)
        self.payouts = Payouts(http)
        self.disputes = Disputes(http)
        self.account = Account(http)
        self.webhook_endpoints = WebhookEndpoints(http)


class _Resource:
    def __init__(self, http: HttpClient) -> None:
        self._http = http


# Every method that changes something takes idempotency_key. One is made for you
# and reused across automatic retries; pass your own, such as your order number,
# so that a retry after your process restarts is safe as well.


class Orders(_Resource):
    def create(
        self,
        *,
        amount: int,
        currency: str,
        intent: Literal["capture", "authorize"] | None = None,
        merchant_reference: str | None = None,
        return_url: str | None = None,
        idempotency_key: str | None = None,
    ) -> t.Order:
        body = {
            "amount": amount,
            "currency": currency,
            "intent": intent,
            "merchant_reference": merchant_reference,
            "return_url": return_url,
        }
        return cast(t.Order, self._http.post("/v1/orders", body, idempotency_key))

    def retrieve(self, id: str) -> t.Order:
        return cast(t.Order, self._http.get(f"/v1/orders/{segment(id)}"))

    def list(
        self, *, limit: int | None = None, starting_after: str | None = None, payment_link: str | None = None
    ) -> t.OrderList:
        """One page, newest first. payment_link keeps only the orders made from that link."""
        query = {"limit": limit, "starting_after": starting_after, "payment_link": payment_link}
        return cast(t.OrderList, self._http.get("/v1/orders", query))

    def list_all(self, *, limit: int = 100) -> Iterator[t.Order]:
        """Every order, fetching pages of ``limit`` as you go."""
        return pages(lambda after: self.list(limit=limit, starting_after=after))

    def confirm(self, id: str, *, payment_method: str, idempotency_key: str | None = None) -> t.CardPayment:
        """Pays the order by card from your server, instead of hosted checkout."""
        body = {"payment_method": payment_method}
        return cast(t.CardPayment, self._http.post(f"/v1/orders/{segment(id)}/confirm", body, idempotency_key))

    def capture(self, id: str, *, idempotency_key: str | None = None) -> t.CardPayment:
        """Takes the money of an authorized order."""
        return cast(t.CardPayment, self._http.post(f"/v1/orders/{segment(id)}/capture", None, idempotency_key))

    def void(self, id: str, *, idempotency_key: str | None = None) -> t.CardPayment:
        """Releases an authorized order without charging the buyer."""
        return cast(t.CardPayment, self._http.post(f"/v1/orders/{segment(id)}/void", None, idempotency_key))

    def retrieve_card_payment(self, id: str) -> t.CardPayment:
        return cast(t.CardPayment, self._http.get(f"/v1/orders/{segment(id)}/card_payment"))

    def retrieve_receipt(self, id: str) -> t.Receipt:
        """Proof that the order is in the sealed record, to check without us."""
        return cast(t.Receipt, self._http.get(f"/v1/orders/{segment(id)}/receipt"))


class PaymentLinks(_Resource):
    def create(
        self,
        *,
        title: str,
        currency: str,
        description: str | None = None,
        pricing: Literal["fixed", "open"] | None = None,
        amount: int | None = None,
        minimum: int | None = None,
        suggested: int | None = None,
        quantity: int | None = None,
        return_url: str | None = None,
        idempotency_key: str | None = None,
    ) -> t.PaymentLink:
        body = {
            "title": title,
            "currency": currency,
            "description": description,
            "pricing": pricing,
            "amount": amount,
            "minimum": minimum,
            "suggested": suggested,
            "quantity": quantity,
            "return_url": return_url,
        }
        return cast(t.PaymentLink, self._http.post("/v1/payment_links", body, idempotency_key))

    def retrieve(self, id: str) -> t.PaymentLink:
        return cast(t.PaymentLink, self._http.get(f"/v1/payment_links/{segment(id)}"))

    def update(
        self,
        id: str,
        *,
        title: str | None = None,
        description: str | None = None,
        active: bool | None = None,
        quantity: int | None = None,
        idempotency_key: str | None = None,
    ) -> t.PaymentLink:
        """Changes only what you pass. The price cannot be changed."""
        body = {"title": title, "description": description, "active": active, "quantity": quantity}
        return cast(t.PaymentLink, self._http.post(f"/v1/payment_links/{segment(id)}", body, idempotency_key))

    def list(self, *, limit: int | None = None, starting_after: str | None = None) -> t.PaymentLinkList:
        """One page, newest first."""
        query = {"limit": limit, "starting_after": starting_after}
        return cast(t.PaymentLinkList, self._http.get("/v1/payment_links", query))

    def list_all(self, *, limit: int = 100) -> Iterator[t.PaymentLink]:
        return pages(lambda after: self.list(limit=limit, starting_after=after))


class SubscriptionPlans(_Resource):
    def create(
        self,
        *,
        name: str,
        amount: int,
        currency: str,
        description: str | None = None,
        period_unit: Literal["week", "month", "year"] | None = None,
        period_count: int | None = None,
        trial_days: int | None = None,
        includes: t.SubscriptionPlanIncludesParams | None = None,
        idempotency_key: str | None = None,
    ) -> t.SubscriptionPlan:
        body = {
            "name": name,
            "amount": amount,
            "currency": currency,
            "description": description,
            "period_unit": period_unit,
            "period_count": period_count,
            "trial_days": trial_days,
            "includes": includes,
        }
        return cast(t.SubscriptionPlan, self._http.post("/v1/subscription_plans", body, idempotency_key))

    def retrieve(self, id: str) -> t.SubscriptionPlan:
        return cast(t.SubscriptionPlan, self._http.get(f"/v1/subscription_plans/{segment(id)}"))

    def update(
        self,
        id: str,
        *,
        name: str | None = None,
        description: str | None = None,
        status: Literal["active", "closed", "ended"] | None = None,
        idempotency_key: str | None = None,
    ) -> t.SubscriptionPlan:
        """Changes only what you pass. The price, period and trial cannot be changed."""
        body = {"name": name, "description": description, "status": status}
        path = f"/v1/subscription_plans/{segment(id)}"
        return cast(t.SubscriptionPlan, self._http.post(path, body, idempotency_key))

    def list(self, *, limit: int | None = None, starting_after: str | None = None) -> t.SubscriptionPlanList:
        """One page, newest first."""
        query = {"limit": limit, "starting_after": starting_after}
        return cast(t.SubscriptionPlanList, self._http.get("/v1/subscription_plans", query))

    def list_all(self, *, limit: int = 100) -> Iterator[t.SubscriptionPlan]:
        return pages(lambda after: self.list(limit=limit, starting_after=after))


class Subscriptions(_Resource):
    """Customers begin a subscription on the plan's page, so there is no create."""

    def retrieve(self, id: str) -> t.Subscription:
        return cast(t.Subscription, self._http.get(f"/v1/subscriptions/{segment(id)}"))

    def list(
        self,
        *,
        limit: int | None = None,
        starting_after: str | None = None,
        status: str | None = None,
        plan: str | None = None,
    ) -> t.SubscriptionList:
        """One page, newest first. status and plan keep only those that match."""
        query = {"limit": limit, "starting_after": starting_after, "status": status, "plan": plan}
        return cast(t.SubscriptionList, self._http.get("/v1/subscriptions", query))

    def list_all(
        self, *, limit: int = 100, status: str | None = None, plan: str | None = None
    ) -> Iterator[t.Subscription]:
        return pages(lambda after: self.list(limit=limit, starting_after=after, status=status, plan=plan))

    def list_payments(self, id: str) -> t.SubscriptionPaymentList:
        """The last 24 payments. Refund one through its order."""
        return cast(t.SubscriptionPaymentList, self._http.get(f"/v1/subscriptions/{segment(id)}/payments"))

    def list_uses(self, id: str) -> t.SubscriptionUseList:
        """The last 30 times something the plan includes was used."""
        return cast(t.SubscriptionUseList, self._http.get(f"/v1/subscriptions/{segment(id)}/uses"))

    def use(self, id: str, *, idempotency_key: str | None = None) -> t.SubscriptionUse:
        """Uses one of what the plan includes, such as today's class."""
        path = f"/v1/subscriptions/{segment(id)}/use"
        return cast(t.SubscriptionUse, self._http.post(path, {}, idempotency_key))

    def cancel(self, id: str, *, immediately: bool | None = None, idempotency_key: str | None = None) -> t.Subscription:
        """Ends it when the period that was paid for is over, or at once."""
        path = f"/v1/subscriptions/{segment(id)}/cancel"
        return cast(t.Subscription, self._http.post(path, {"immediately": immediately}, idempotency_key))

    def pause(self, id: str, *, months: int | None = None, idempotency_key: str | None = None) -> t.Subscription:
        """From the end of the period, for so many months, or until you resume it."""
        path = f"/v1/subscriptions/{segment(id)}/pause"
        return cast(t.Subscription, self._http.post(path, {"months": months}, idempotency_key))

    def resume(self, id: str, *, idempotency_key: str | None = None) -> t.Subscription:
        path = f"/v1/subscriptions/{segment(id)}/resume"
        return cast(t.Subscription, self._http.post(path, {}, idempotency_key))


class Invoices(_Resource):
    """Invoices and quotes; kind tells them apart."""

    def create(self, params: t.InvoiceCreateParams, *, idempotency_key: str | None = None) -> t.Invoice:
        """Starts a draft. Nobody sees it until you send it."""
        return cast(t.Invoice, self._http.post("/v1/invoices", dict(params), idempotency_key))

    def retrieve(self, id: str) -> t.Invoice:
        return cast(t.Invoice, self._http.get(f"/v1/invoices/{segment(id)}"))

    def update(self, id: str, params: t.InvoiceUpdateParams, *, idempotency_key: str | None = None) -> t.Invoice:
        """Changes only what you pass. Once sent, only due_on and remind."""
        return self._act(id, "", dict(params), idempotency_key)

    def send(self, id: str, *, email: bool | None = None, idempotency_key: str | None = None) -> t.Invoice:
        """Numbers a draft and emails it, or with email=False leaves its url to you."""
        return self._act(id, "/send", {"email": email}, idempotency_key)

    def cancel(self, id: str, *, idempotency_key: str | None = None) -> t.Invoice:
        """Nobody can pay or accept it any more."""
        return self._act(id, "/cancel", {}, idempotency_key)

    def discard(self, id: str, *, idempotency_key: str | None = None) -> t.Invoice:
        """Deletes a draft for good."""
        return self._act(id, "/discard", {}, idempotency_key)

    def remind(self, id: str, *, idempotency_key: str | None = None) -> t.Invoice:
        """Emails the customer again, at most once in 24 hours."""
        return self._act(id, "/remind", {}, idempotency_key)

    def record_payment(
        self,
        id: str,
        *,
        amount: int,
        method: Literal["cash", "bank_transfer", "cheque", "other"],
        paid_on: str | None = None,
        idempotency_key: str | None = None,
    ) -> t.Invoice:
        """Counts money you were paid directly."""
        body = {"amount": amount, "method": method, "paid_on": paid_on}
        return self._act(id, "/payments", body, idempotency_key)

    def remove_payment(self, id: str, payment_id: str, *, idempotency_key: str | None = None) -> t.Invoice:
        """Takes back a payment recorded by mistake."""
        return self._act(id, f"/payments/{segment(payment_id)}/remove", {}, idempotency_key)

    def list(
        self,
        *,
        kind: Literal["invoice", "quote"] | None = None,
        status: Literal["all", "draft", "unpaid", "overdue", "paid", "cancelled"] | None = None,
        search: str | None = None,
        limit: int | None = None,
        starting_after: str | None = None,
    ) -> t.InvoiceList:
        """One page, newest first."""
        query = {"kind": kind, "status": status, "search": search, "limit": limit, "starting_after": starting_after}
        return cast(t.InvoiceList, self._http.get("/v1/invoices", query))

    def list_all(self, *, kind: Literal["invoice", "quote"] | None = None, limit: int = 100) -> Iterator[t.Invoice]:
        """Every invoice, or every quote, newest first."""
        return pages(lambda after: self.list(kind=kind, limit=limit, starting_after=after))

    def _act(self, id: str, action: str, body: dict[str, Any], idempotency_key: str | None) -> t.Invoice:
        return cast(t.Invoice, self._http.post(f"/v1/invoices/{segment(id)}{action}", body, idempotency_key))


class Refunds(_Resource):
    def create(
        self, order_id: str, *, amount: int | None = None, reason: str | None = None, idempotency_key: str | None = None
    ) -> t.Refund:
        """Refunds an order. Leave amount out to refund everything that is left."""
        body = {"amount": amount, "reason": reason}
        return cast(t.Refund, self._http.post(f"/v1/orders/{segment(order_id)}/refunds", body, idempotency_key))

    def list(self, order_id: str) -> t.RefundList:
        """Every refund of one order."""
        return cast(t.RefundList, self._http.get(f"/v1/orders/{segment(order_id)}/refunds"))

    def retrieve(self, id: str) -> t.Refund:
        return cast(t.Refund, self._http.get(f"/v1/refunds/{segment(id)}"))


class Balance(_Resource):
    def retrieve(self, *, currency: str | None = None) -> t.Balance:
        return cast(t.Balance, self._http.get("/v1/balance", {"currency": currency}))


class Holds(_Resource):
    def list(
        self, *, status: Literal["active", "released", "consumed"] | None = None, currency: str | None = None
    ) -> t.HoldList:
        return cast(t.HoldList, self._http.get("/v1/holds", {"status": status, "currency": currency}))


class Payouts(_Resource):
    def list(self, *, limit: int | None = None, starting_after: str | None = None) -> t.PayoutList:
        return cast(t.PayoutList, self._http.get("/v1/payouts", {"limit": limit, "starting_after": starting_after}))

    def list_all(self, *, limit: int = 100) -> Iterator[t.Payout]:
        return pages(lambda after: self.list(limit=limit, starting_after=after))

    def retrieve(self, id: str) -> t.Payout:
        """One payout with a summary of what it is made of."""
        return cast(t.Payout, self._http.get(f"/v1/payouts/{segment(id)}"))

    def list_transactions(
        self, id: str, *, limit: int | None = None, starting_after: str | None = None
    ) -> t.PayoutTransactionList:
        """The payments, refunds and disputes behind a payout, oldest first. ``limit`` goes up to 1000."""
        params = {"limit": limit, "starting_after": starting_after}
        return cast(t.PayoutTransactionList, self._http.get(f"/v1/payouts/{segment(id)}/transactions", params))

    def list_all_transactions(self, id: str, *, limit: int = 1000) -> Iterator[t.PayoutTransaction]:
        """Every one of them, fetching pages as you go. Their ``net`` adds up to the payout."""
        return pages(lambda after: self.list_transactions(id, limit=limit, starting_after=after))


class Disputes(_Resource):
    def list(self, *, limit: int | None = None, starting_after: str | None = None) -> t.DisputeList:
        return cast(t.DisputeList, self._http.get("/v1/disputes", {"limit": limit, "starting_after": starting_after}))

    def list_all(self, *, limit: int = 100) -> Iterator[t.Dispute]:
        return pages(lambda after: self.list(limit=limit, starting_after=after))

    def retrieve(self, id: str) -> t.Dispute:
        return cast(t.Dispute, self._http.get(f"/v1/disputes/{segment(id)}"))

    def update(
        self,
        id: str,
        *,
        evidence: t.DisputeEvidence | None = None,
        submit: bool | None = None,
        idempotency_key: str | None = None,
    ) -> t.Dispute:
        """Saves evidence, and sends it when submit is true."""
        body = {"evidence": evidence, "submit": submit}
        return cast(t.Dispute, self._http.post(f"/v1/disputes/{segment(id)}", body, idempotency_key))

    def close(self, id: str, *, reason: str | None = None, idempotency_key: str | None = None) -> t.Dispute:
        """Concedes the dispute. This cannot be undone."""
        return cast(
            t.Dispute, self._http.post(f"/v1/disputes/{segment(id)}/close", {"reason": reason}, idempotency_key)
        )


class Account(_Resource):
    def retrieve(self) -> t.Account:
        return cast(t.Account, self._http.get("/v1/account"))

    def create_onboarding_link(
        self,
        *,
        legal_name: str | None = None,
        support_email: str | None = None,
        business_type: str | None = None,
        country: str | None = None,
        first_name: str | None = None,
        last_name: str | None = None,
        return_url: str | None = None,
        refresh_url: str | None = None,
        idempotency_key: str | None = None,
    ) -> t.AccountLink:
        body = {
            "legal_name": legal_name,
            "support_email": support_email,
            "business_type": business_type,
            "country": country,
            "first_name": first_name,
            "last_name": last_name,
            "return_url": return_url,
            "refresh_url": refresh_url,
        }
        return cast(t.AccountLink, self._http.post("/v1/account/onboarding_link", body, idempotency_key))


class WebhookEndpoints(_Resource):
    def create(
        self, *, url: str, enabled_events: Sequence[str] | None = None, idempotency_key: str | None = None
    ) -> t.WebhookEndpoint:
        """Store the secret in the answer: no other call returns it."""
        body = {"url": url, "enabled_events": None if enabled_events is None else [*enabled_events]}
        return cast(t.WebhookEndpoint, self._http.post("/v1/webhook_endpoints", body, idempotency_key))

    def list(self) -> t.WebhookEndpointList:
        return cast(t.WebhookEndpointList, self._http.get("/v1/webhook_endpoints"))

    def retrieve(self, id: str) -> t.WebhookEndpoint:
        return cast(t.WebhookEndpoint, self._http.get(f"/v1/webhook_endpoints/{segment(id)}"))

    def disable(self, id: str) -> t.WebhookEndpoint:
        return cast(t.WebhookEndpoint, self._http.post(f"/v1/webhook_endpoints/{segment(id)}/disable"))

    def list_deliveries(
        self, id: str, *, status: str | None = None, limit: int | None = None, starting_after: str | None = None
    ) -> t.WebhookDeliveryList:
        query = {"status": status, "limit": limit, "starting_after": starting_after}
        return cast(t.WebhookDeliveryList, self._http.get(f"/v1/webhook_endpoints/{segment(id)}/deliveries", query))

    def list_all_deliveries(
        self, id: str, *, status: str | None = None, limit: int = 100
    ) -> Iterator[t.WebhookDelivery]:
        return pages(
            lambda after: self.list_deliveries(id, status=status, limit=limit, starting_after=after), cursor="event"
        )

    def retrieve_delivery(self, id: str, event_id: str) -> t.WebhookDeliveryDetail:
        """One delivery with the body that was sent and what your server answered each time."""
        path = f"/v1/webhook_endpoints/{segment(id)}/deliveries/{segment(event_id)}"
        return cast(t.WebhookDeliveryDetail, self._http.get(path))

    def resend(self, id: str, *, event_id: str) -> t.WebhookDelivery:
        """Queues one more delivery of an event."""
        return cast(
            t.WebhookDelivery, self._http.post(f"/v1/webhook_endpoints/{segment(id)}/resend", {"event_id": event_id})
        )

    def resend_failed(self, id: str) -> t.WebhookResendSummary:
        """Queues everything that ran out of attempts, up to 1,000 at a time."""
        return cast(t.WebhookResendSummary, self._http.post(f"/v1/webhook_endpoints/{segment(id)}/resend_failed"))

    def send_test(self, id: str, *, event_type: str | None = None) -> t.WebhookDelivery:
        """Sends an invented event, signed like a real one. order.completed unless you name another."""
        return cast(
            t.WebhookDelivery, self._http.post(f"/v1/webhook_endpoints/{segment(id)}/test", {"event_type": event_type})
        )
