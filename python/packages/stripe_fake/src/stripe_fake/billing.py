"""Stripe Billing: products, prices, subscriptions, invoices, Checkout and the customer portal.

Subscriptions run on the fake's clock. When a period ends, a draft invoice is made for the next one; it is
finalised and paid an hour later, as in Stripe, so usage can still be added to it. A renewal the card refuses
is retried after 3, 5 and 7 days while the subscription is past_due, and then the subscription is cancelled.
"""

import calendar
import time
from collections.abc import Callable

from .errors import StripeError, invalid
from .store import render

HOUR = 3_600
DAY = 86_400
RETRY_DAYS = (3, 5, 7)
MINIMUM_CHARGE = 50  # Stripe cannot charge less; it carries the amount to the next invoice
ENDED = {"canceled", "incomplete_expired"}


def add_months(unix: int, months: int, anchor_day: int) -> int:
    """The same day of a later month, or its last day when it is shorter."""
    t = time.gmtime(unix)
    index = t.tm_year * 12 + t.tm_mon - 1 + months
    year, month = index // 12, index % 12 + 1
    day = min(anchor_day, calendar.monthrange(year, month)[1])
    return calendar.timegm((year, month, day, t.tm_hour, t.tm_min, t.tm_sec))


class BillingApi:
    """Mixed into StripeApi, which provides the store, clock, events and parameter helpers."""

    def billing_routes(self, r: Callable) -> None:
        r("POST", r"/v1/products", self.create_product)
        r("GET", r"/v1/products/(prod_\w+)", self.get_product)
        r("POST", r"/v1/prices", self.create_price)
        r("GET", r"/v1/prices", self.list_prices)
        r("GET", r"/v1/prices/(price_\w+)", self.get_price)
        r("POST", r"/v1/customers/(cus_\w+)", self.update_customer)
        r("POST", r"/v1/checkout/sessions", self.create_checkout_session)
        r("GET", r"/v1/checkout/sessions/(cs_\w+)", self.get_checkout_session)
        r("POST", r"/v1/checkout/sessions/(cs_\w+)/expire", self.expire_checkout_session)
        r("GET", r"/v1/subscriptions", self.list_subscriptions)
        r("GET", r"/v1/subscriptions/(sub_\w+)", self.get_subscription)
        r("POST", r"/v1/subscriptions/(sub_\w+)", self.update_subscription)
        r("DELETE", r"/v1/subscriptions/(sub_\w+)", self.cancel_subscription)
        r("POST", r"/v1/invoiceitems", self.create_invoice_item)
        r("GET", r"/v1/invoiceitems", self.list_invoice_items)
        r("GET", r"/v1/invoiceitems/(ii_\w+)", self.get_invoice_item)
        r("POST", r"/v1/invoices", self.create_invoice)
        r("GET", r"/v1/invoices", self.list_invoices)
        r("GET", r"/v1/invoices/(in_\w+)", self.get_invoice)
        r("POST", r"/v1/invoices/(in_\w+)/finalize", self.finalize_invoice)
        r("POST", r"/v1/invoices/(in_\w+)/pay", self.pay_invoice)
        r("POST", r"/v1/invoices/(in_\w+)/void", self.void_invoice)
        r("POST", r"/v1/billing_portal/configurations", self.create_portal_configuration)
        r("GET", r"/v1/billing_portal/configurations", self.list_portal_configurations)
        r("POST", r"/v1/billing_portal/sessions", self.create_portal_session)

    # ---- products, prices, customers -------------------------------------------------------

    def create_product(self, req):
        p = self._params(req, {"name", "description", "active", "statement_descriptor", "tax_code"})
        product = {
            "id": self.store.new_id("prod"),
            "object": "product",
            "active": True,
            "created": self.clock.now(),
            "description": p.get("description"),
            "livemode": False,
            "metadata": self._metadata(p),
            "name": self._required(p, "name"),
            "_account": None,
        }
        self.store.add("product", product)
        self._event("product.created", product)
        return product

    def get_product(self, req, product_id: str):
        return self._get(req, "product", product_id, "product")

    def create_price(self, req):
        p = self._params(
            req,
            {"product", "currency", "unit_amount", "recurring", "lookup_key", "transfer_lookup_key", "nickname",
             "product_data", "tax_behavior"},
        )  # fmt: skip
        currency = self._required(p, "currency").lower()
        amount = self._int(p, "unit_amount", required=True, minimum=0)
        if data := p.get("product_data"):
            product = self.create_product(self._internal_request(dict(data)))
        else:
            product = self._get(req, "product", self._required(p, "product"), "product")
        key = p.get("lookup_key") or None
        if key and (holder := next((x for x in self.store.all("price") if x["lookup_key"] == key), None)):
            if not self._bool(p, "transfer_lookup_key"):
                raise invalid(
                    f"A price (`{holder['id']}`) already uses that lookup key. To transfer it from that price, use "
                    "transfer_lookup_key.",
                    "lookup_key",
                )
            holder["lookup_key"] = None
        recurring = p.get("recurring")
        price = {
            "id": self.store.new_id("price"),
            "object": "price",
            "active": True,
            "billing_scheme": "per_unit",
            "created": self.clock.now(),
            "currency": currency,
            "livemode": False,
            "lookup_key": key,
            "metadata": self._metadata(p),
            "nickname": p.get("nickname"),
            "product": product["id"],
            "recurring": {
                "interval": recurring.get("interval", "month"),
                "interval_count": int(recurring.get("interval_count", 1)),
                "usage_type": "licensed",
            }
            if recurring
            else None,
            "type": "recurring" if recurring else "one_time",
            "unit_amount": amount,
            "unit_amount_decimal": str(amount),
            "_account": None,
        }
        self.store.add("price", price)
        self._event("price.created", price)
        return price

    def get_price(self, req, price_id: str):
        return self._get(req, "price", price_id, "price")

    def list_prices(self, req):
        prices = self.store.all("price")
        if keys := req.params.get("lookup_keys"):
            prices = [x for x in prices if x["lookup_key"] in keys]
        if req.params.get("active") is not None:
            prices = [x for x in prices if x["active"] == self._bool(req.params, "active")]
        return self._list(req, prices, "/v1/prices", {"product": "product"})

    def update_customer(self, req, cus_id: str):
        p = self._params(req, {"email", "name", "description", "invoice_settings", "phone", "address"})
        customer = self._get(req, "customer", cus_id, "customer")
        for name in ("email", "name", "description"):
            if name in p:
                customer[name] = p[name] or None
        settings = p.get("invoice_settings") or {}
        if "default_payment_method" in settings:
            self._set_default_card(customer, settings["default_payment_method"] or None)
        customer["metadata"] = self._metadata(p, customer["metadata"])
        self._event("customer.updated", customer)
        return customer

    def _set_default_card(self, customer: dict, pm_id: str | None) -> None:
        if pm_id:
            self._known_payment_method(pm_id, customer["id"])
        customer["invoice_settings"]["default_payment_method"] = pm_id

    # ---- Checkout --------------------------------------------------------------------------

    CHECKOUT_PARAMS = {
        "mode", "customer", "line_items", "success_url", "cancel_url", "subscription_data", "client_reference_id",
        "allow_promotion_codes", "billing_address_collection", "customer_update", "payment_method_collection",
        "payment_method_types", "locale", "expires_at",
    }  # fmt: skip

    def create_checkout_session(self, req):
        p = self._params(req, self.CHECKOUT_PARAMS)
        if p.get("mode") != "subscription":
            raise invalid("The fake only has Checkout for subscriptions.", "mode")
        customer = self._get(req, "customer", self._required(p, "customer"), "customer")
        items = p.get("line_items") or []
        if len(items) != 1:
            raise invalid("The fake takes exactly one line item.", "line_items")
        price = self._get(req, "price", self._required(items[0], "price"), "price")
        if not price["recurring"]:
            raise invalid("You must provide at least one recurring price in `subscription` mode.", "line_items[0]")
        now = self.clock.now()
        cs_id = self.store.new_id("cs_test")
        session = {
            "id": cs_id,
            "object": "checkout.session",
            "amount_total": price["unit_amount"],
            "cancel_url": p.get("cancel_url"),
            "client_reference_id": p.get("client_reference_id"),
            "created": now,
            "currency": price["currency"],
            "customer": customer["id"],
            "expires_at": self._int(p, "expires_at") or now + DAY,
            "invoice": None,
            "livemode": False,
            "metadata": self._metadata(p),
            "mode": "subscription",
            "payment_status": "unpaid",
            "status": "open",
            "subscription": None,
            "success_url": self._required(p, "success_url"),
            "url": f"{self.config.base_url}/_fake/checkout/{cs_id}",
            "_price": price["id"],
            "_subscription_metadata": self._metadata(p.get("subscription_data") or {}),
            "_account": None,
        }
        self.store.add("checkout.session", session)
        self.store.at(session["expires_at"], lambda: self._expire_checkout(session))
        return session

    def get_checkout_session(self, req, cs_id: str):
        return self._get(req, "checkout.session", cs_id, "checkout.session")

    def expire_checkout_session(self, req, cs_id: str):
        self._params(req, set())
        session = self._get(req, "checkout.session", cs_id, "checkout.session")
        if session["status"] != "open":
            raise invalid(
                f'Only Checkout Sessions with a status in ["open"] can be expired. This Checkout Session has a status '
                f"of {session['status']}."
            )
        self._expire_checkout(session)
        return session

    def _expire_checkout(self, session: dict) -> None:
        if session["status"] == "open":
            session.update(status="expired", url=None)
            self._event("checkout.session.expired", session)

    def complete_checkout(self, cs_id: str, card: str) -> dict:
        """The customer pays on the hosted page. A refused card leaves the session open."""
        session = self.store.get(cs_id, "checkout.session")
        if session is None or session["status"] != "open":
            raise invalid("This page has expired. Go back and start again.")
        customer = self.store.objects[session["customer"]]
        price = self.store.objects[session["_price"]]
        pm = self._attach_card(customer, card)
        now = self.clock.now()
        subscription = self._new_subscription(customer, price, pm, session["_subscription_metadata"], now)
        item = subscription["items"]["data"][0]
        invoice = self._draft_invoice(customer, subscription, "subscription_create")
        self._add_line(invoice, self._price_line(price, item["current_period_start"], item["current_period_end"]))
        try:
            self._finalize(invoice, quiet=True)
            self._charge_invoice(invoice, pm, present=True, quiet=True)
        except StripeError:
            invoice["_hidden"] = True
            raise
        customer["invoice_settings"]["default_payment_method"] = pm
        subscription.update(status="active", latest_invoice=invoice["id"])
        self.store.add("subscription", subscription)
        self._schedule_renewal(subscription)
        session.update(
            status="complete", payment_status="paid", url=None, subscription=subscription["id"], invoice=invoice["id"]
        )
        self._event("customer.updated", customer)
        self._event("customer.subscription.created", subscription)
        for name in ("created", "finalized", "paid"):
            self._event(f"invoice.{name}", invoice)
        self._event("checkout.session.completed", session)
        return session

    def _attach_card(self, customer: dict, card: str) -> str:
        request = self._internal_request({"customer": customer["id"]})
        return self.attach_payment_method(request, card)["id"]

    # ---- subscriptions ---------------------------------------------------------------------

    def _new_subscription(self, customer: dict, price: dict, pm: str, metadata: dict, now: int) -> dict:
        sub_id = self.store.new_id("sub")
        subscription = {
            "id": sub_id,
            "object": "subscription",
            "billing_cycle_anchor": now,
            "cancel_at": None,
            "cancel_at_period_end": False,
            "canceled_at": None,
            "collection_method": "charge_automatically",
            "created": now,
            "currency": price["currency"],
            "customer": customer["id"],
            "default_payment_method": pm,
            "ended_at": None,
            "items": {
                "object": "list",
                "data": [
                    {
                        "id": self.store.new_id("si"),
                        "object": "subscription_item",
                        "created": now,
                        "current_period_start": now,
                        "current_period_end": self._next_period_end(price, now, now),
                        "metadata": {},
                        "price": render(price),
                        "quantity": 1,
                        "subscription": sub_id,
                    }
                ],
                "has_more": False,
                "url": f"/v1/subscription_items?subscription={sub_id}",
            },
            "latest_invoice": None,
            "livemode": False,
            "metadata": metadata,
            "start_date": now,
            "status": "incomplete",
            "trial_end": None,
            "_account": None,
        }
        return subscription

    @staticmethod
    def _next_period_end(price: dict, start: int, anchor: int) -> int:
        recurring = price["recurring"]
        count = recurring["interval_count"]
        match recurring["interval"]:
            case "day":
                return start + count * DAY
            case "week":
                return start + count * 7 * DAY
            case "year":
                count *= 12
        return add_months(start, count, time.gmtime(anchor).tm_mday)

    def list_subscriptions(self, req):
        items = self.store.all("subscription")
        status = req.params.get("status")
        if status != "all":
            items = [s for s in items if (s["status"] == status if status else s["status"] not in ENDED)]
        return self._list(req, items, "/v1/subscriptions", {"customer": "customer"})

    def get_subscription(self, req, sub_id: str):
        return self._get(req, "subscription", sub_id, "subscription")

    def update_subscription(self, req, sub_id: str):
        p = self._params(
            req,
            {"items", "cancel_at_period_end", "proration_behavior", "payment_behavior", "default_payment_method",
             "description", "off_session"},
        )  # fmt: skip
        subscription = self._get(req, "subscription", sub_id, "subscription")
        if subscription["status"] in ENDED:
            raise invalid(f"A canceled subscription can only update its cancellation_details and metadata: {sub_id}")
        proration = p.get("proration_behavior", "create_prorations")
        if proration not in ("create_prorations", "always_invoice", "none"):
            raise invalid(f"Invalid proration_behavior: {proration}", "proration_behavior")
        item = subscription["items"]["data"][0]
        previous: dict = {}
        if pm := p.get("default_payment_method"):
            self._known_payment_method(pm, subscription["customer"])
        if changes := p.get("items"):
            if len(changes) != 1 or changes[0].get("id") != item["id"]:
                raise invalid("The fake keeps one item per subscription: pass items[0][id].", "items")
            price = self._get(req, "price", self._required(changes[0], "price"), "price")
            if price["id"] != item["price"]["id"]:
                self._change_price(subscription, item, price, proration, p.get("payment_behavior", "allow_incomplete"))
                previous["items"] = {"data": [{**render(item), "price": render(item["price"])}]}
                item["price"] = render(price)
        if pm:
            subscription["default_payment_method"] = pm
        if "cancel_at_period_end" in p:
            stop = self._bool(p, "cancel_at_period_end")
            if stop != subscription["cancel_at_period_end"]:
                previous["cancel_at_period_end"] = not stop
            subscription.update(
                cancel_at_period_end=stop,
                cancel_at=item["current_period_end"] if stop else None,
                canceled_at=self.clock.now() if stop else None,
            )
        subscription["metadata"] = self._metadata(p, subscription["metadata"])
        self._event("customer.subscription.updated", subscription, previous=previous)
        return subscription

    def _change_price(self, subscription: dict, item: dict, price: dict, proration: str, behaviour: str) -> None:
        if proration == "none":
            return
        now = self.clock.now()
        start, end = item["current_period_start"], item["current_period_end"]
        left = max(end - now, 0) / (end - start)
        old = item["price"]
        lines = [
            self._line(-round(old["unit_amount"] * left), f"Unused time on {self._name(old)}", now, end, old["id"]),
            self._line(
                round(price["unit_amount"] * left), f"Remaining time on {self._name(price)}", now, end, price["id"]
            ),
        ]
        customer = self.store.objects[subscription["customer"]]
        if proration == "create_prorations":
            for line in lines:
                self._new_item(customer, line, subscription)
            return
        invoice = self._draft_invoice(customer, subscription, "subscription_update")
        for line in lines:
            self._add_line(invoice, line)
        strict = behaviour == "error_if_incomplete"
        try:
            self._finalize(invoice, quiet=True)
            self._charge_invoice(invoice, self._card_for(invoice), present=False, quiet=True)
        except StripeError:
            if strict:  # nothing changes, as if the request was never made
                invoice["_hidden"] = True
                raise
            self._renewal_failed(invoice)
        subscription["latest_invoice"] = invoice["id"]
        for name in ("created", "finalized") + (("paid",) if invoice["status"] == "paid" else ()):
            self._event(f"invoice.{name}", invoice)

    def cancel_subscription(self, req, sub_id: str):
        self._params(req, {"invoice_now", "prorate", "cancellation_details"})
        subscription = self._get(req, "subscription", sub_id, "subscription")
        if subscription["status"] in ENDED:
            raise invalid(f"No such subscription: '{sub_id}'", "id", "resource_missing")
        self._end(subscription)
        return subscription

    def _end(self, subscription: dict) -> None:
        now = self.clock.now()
        subscription.update(status="canceled", canceled_at=subscription["canceled_at"] or now, ended_at=now)
        self._event("customer.subscription.deleted", subscription)

    def _schedule_renewal(self, subscription: dict) -> None:
        end = subscription["items"]["data"][0]["current_period_end"]
        self.store.at(end, lambda: self._renew(subscription))

    def _renew(self, subscription: dict) -> None:
        self._current = None
        if subscription["status"] in ENDED:
            return
        if subscription["cancel_at_period_end"]:
            self._end(subscription)
            return
        item = subscription["items"]["data"][0]
        start = item["current_period_end"]
        previous = {"items": {"data": [render(item)]}}
        item["current_period_start"] = start
        item["current_period_end"] = self._next_period_end(item["price"], start, subscription["billing_cycle_anchor"])
        customer = self.store.objects[subscription["customer"]]
        invoice = self._draft_invoice(customer, subscription, "subscription_cycle")
        self._add_line(invoice, self._price_line(item["price"], start, item["current_period_end"]))
        self._take_pending_items(invoice)
        subscription["latest_invoice"] = invoice["id"]
        self._event("customer.subscription.updated", subscription, previous=previous)
        self._event("invoice.created", invoice)
        self._advance_later(invoice)
        self._schedule_renewal(subscription)

    def _name(self, price: dict) -> str:
        return self.store.objects[price["product"]]["name"]

    # ---- invoices --------------------------------------------------------------------------

    def _draft_invoice(self, customer: dict, subscription: dict | None, reason: str) -> dict:
        now = self.clock.now()
        in_id = self.store.new_id("in")
        invoice = {
            "id": in_id,
            "object": "invoice",
            "amount_due": 0,
            "amount_paid": 0,
            "amount_remaining": 0,
            "attempt_count": 0,
            "attempted": False,
            "auto_advance": True,
            "billing_reason": reason,
            "collection_method": "charge_automatically",
            "created": now,
            "currency": subscription["currency"] if subscription else "usd",
            "customer": customer["id"],
            "customer_email": customer["email"],
            "customer_name": customer["name"],
            "description": None,
            "ending_balance": None,
            "hosted_invoice_url": None,
            "invoice_pdf": None,
            "lines": {"object": "list", "data": [], "has_more": False, "url": f"/v1/invoices/{in_id}/lines"},
            "livemode": False,
            "metadata": {},
            "next_payment_attempt": now + HOUR,
            "number": None,
            "parent": {
                "type": "subscription_details",
                "quote_details": None,
                "subscription_details": {
                    "subscription": subscription["id"],
                    "metadata": dict(subscription["metadata"]),
                },
            }
            if subscription
            else None,
            "period_end": now,
            "period_start": now,
            "starting_balance": customer.get("balance", 0),
            "status": "draft",
            "status_transitions": {
                "finalized_at": None, "marked_uncollectible_at": None, "paid_at": None, "voided_at": None,
            },
            "subtotal": 0,
            "total": 0,
            "_payments": [],
            "_account": None,
        }  # fmt: skip
        return self.store.add("invoice", invoice)

    def _line(self, amount: int, description: str, start: int, end: int, price: str | None = None) -> dict:
        return {
            "id": self.store.new_id("il"),
            "object": "line_item",
            "amount": amount,
            "description": description,
            "metadata": {},
            "period": {"start": start, "end": end},
            "pricing": {"type": "price_details", "price_details": {"price": price}} if price else None,
            "quantity": 1,
        }

    def _price_line(self, price: dict, start: int, end: int) -> dict:
        amount = price["unit_amount"]
        text = f"1 x {self._name(price)} (at ${amount / 100:,.2f} / {price['recurring']['interval']})"
        return self._line(amount, text, start, end, price["id"])

    def _add_line(self, invoice: dict, line: dict) -> None:
        invoice["lines"]["data"].append({**line, "invoice": invoice["id"]})
        total = sum(x["amount"] for x in invoice["lines"]["data"])
        due = max(total + invoice["starting_balance"], 0)
        invoice.update(subtotal=total, total=total, amount_due=due, amount_remaining=due)

    def _advance_later(self, invoice: dict) -> None:
        self.store.at(self.clock.now() + HOUR, lambda: self._advance(invoice))

    def _advance(self, invoice: dict) -> None:
        self._current = None
        if invoice["status"] == "draft":
            self._finalize(invoice)
        self._collect(invoice)

    def _finalize(self, invoice: dict, quiet: bool = False) -> None:
        now = self.clock.now()
        customer = self.store.objects[invoice["customer"]]
        balance = customer.get("balance", 0) + invoice["total"]
        # What Stripe cannot charge (a credit, or less than the minimum) waits for the next invoice.
        due = balance if balance >= MINIMUM_CHARGE else 0
        customer["balance"] = balance - due
        number = sum(1 for i in self.store.all("invoice") if i["customer"] == customer["id"] and i["number"]) + 1
        page = f"{self.config.base_url}/_fake/invoice/{invoice['id']}"
        invoice.update(
            status="open",
            number=f"{customer['id'][-8:].upper()}-{number:04d}",
            amount_due=due,
            amount_remaining=due,
            ending_balance=customer["balance"],
            hosted_invoice_url=page,
            invoice_pdf=f"{page}/pdf",
        )
        invoice["status_transitions"]["finalized_at"] = now
        if not quiet:
            self._event("invoice.finalized", invoice)

    def _card_for(self, invoice: dict) -> str | None:
        subscription = self._subscription_of(invoice)
        customer = self.store.objects[invoice["customer"]]
        return (subscription and subscription["default_payment_method"]) or customer["invoice_settings"][
            "default_payment_method"
        ]

    def _subscription_of(self, invoice: dict) -> dict | None:
        parent = invoice["parent"]
        return self.store.objects.get(parent["subscription_details"]["subscription"]) if parent else None

    def _charge_invoice(self, invoice: dict, pm: str | None, *, present: bool, quiet: bool = False) -> None:
        """Pays an open invoice, or raises the card's 402. present: the customer is there to pass 3D Secure."""
        if invoice["amount_due"]:
            invoice.update(attempted=True, attempt_count=invoice["attempt_count"] + 1)
            if not pm:
                raise StripeError(402, "There is no card to charge.", type="card_error", code="missing")
            pi = self.create_payment_intent(
                self._internal_request(
                    {
                        "amount": invoice["amount_due"],
                        "currency": invoice["currency"],
                        "customer": invoice["customer"],
                        "payment_method": pm,
                        "confirm": "true",
                        "description": f"Invoice {invoice['number']}",
                    }
                )
            )
            if pi["status"] == "requires_action":
                if not present:
                    pi.update(status="requires_payment_method", next_action=None)
                    raise StripeError(
                        402, "Your card needs to be authenticated.", type="card_error", code="authentication_required"
                    )
                self.finish_authentication(pi["id"], succeed=True)
            invoice["_payments"].append(
                {
                    "id": self.store.new_id("inpay"),
                    "object": "invoice_payment",
                    "amount_paid": invoice["amount_due"],
                    "amount_requested": invoice["amount_due"],
                    "created": self.clock.now(),
                    "currency": invoice["currency"],
                    "invoice": invoice["id"],
                    "is_default": True,
                    "livemode": False,
                    "payment": {"type": "payment_intent", "payment_intent": pi["id"]},
                    "status": "paid",
                }
            )
        invoice.update(status="paid", amount_paid=invoice["amount_due"], amount_remaining=0, next_payment_attempt=None)
        invoice["status_transitions"]["paid_at"] = self.clock.now()
        if not quiet:
            self._event("invoice.paid", invoice)
            self._event("invoice.payment_succeeded", invoice)

    def _collect(self, invoice: dict) -> None:
        """An automatic attempt: the first one, or a retry."""
        subscription = self._subscription_of(invoice)
        if invoice["status"] != "open" or (subscription and subscription["status"] in ENDED):
            return
        try:
            self._charge_invoice(invoice, self._card_for(invoice), present=False)
        except StripeError:
            self._renewal_failed(invoice)
        else:
            self._recovered(invoice)

    def _renewal_failed(self, invoice: dict) -> None:
        subscription = self._subscription_of(invoice)
        attempt = invoice["attempt_count"]
        retry = attempt <= len(RETRY_DAYS)
        due = self.clock.now() + RETRY_DAYS[attempt - 1] * DAY if retry else None
        invoice["next_payment_attempt"] = due
        self._event("invoice.payment_failed", invoice)
        if retry:
            self.store.at(due, lambda: self._collect(invoice))
        if subscription is None:
            return
        if not retry:
            self._end(subscription)
        elif subscription["status"] != "past_due":
            previous = {"status": subscription["status"]}
            subscription["status"] = "past_due"
            self._event("customer.subscription.updated", subscription, previous=previous)

    def _recovered(self, invoice: dict) -> None:
        subscription = self._subscription_of(invoice)
        if subscription and subscription["status"] == "past_due":
            subscription["status"] = "active"
            self._event("customer.subscription.updated", subscription, previous={"status": "past_due"})

    def list_invoices(self, req):
        items = self.store.all("invoice")
        if sub_id := req.params.get("subscription"):
            items = [i for i in items if (s := self._subscription_of(i)) and s["id"] == sub_id]
        return self._list(req, items, "/v1/invoices", {"customer": "customer", "status": "status"})

    def get_invoice(self, req, in_id: str):
        invoice = self._get(req, "invoice", in_id, "invoice")
        expand = req.params.get("expand") or []
        if not any(path.split(".")[0] == "payments" for path in ([expand] if isinstance(expand, str) else expand)):
            return invoice
        payments = {"object": "list", "data": invoice["_payments"], "has_more": False, "url": "/v1/invoice_payments"}
        return {**invoice, "payments": payments}

    def create_invoice(self, req):
        p = self._params(
            req,
            {"customer", "auto_advance", "collection_method", "description", "pending_invoice_items_behavior",
             "currency", "default_payment_method"},
        )  # fmt: skip
        customer = self._get(req, "customer", self._required(p, "customer"), "customer")
        invoice = self._draft_invoice(customer, None, "manual")
        invoice.update(description=p.get("description"), metadata=self._metadata(p))
        invoice["auto_advance"] = self._bool(p, "auto_advance", default=False)
        if p.get("pending_invoice_items_behavior") == "include":
            self._take_pending_items(invoice)
        self._event("invoice.created", invoice)
        if invoice["auto_advance"]:
            self._advance_later(invoice)
        return invoice

    def finalize_invoice(self, req, in_id: str):
        p = self._params(req, {"auto_advance"})
        invoice = self._get(req, "invoice", in_id, "invoice")
        if invoice["status"] != "draft":
            raise invalid("This invoice is already finalized, you can't re-finalize it.", code="invoice_not_editable")
        self._finalize(invoice)
        if self._bool(p, "auto_advance", default=invoice["auto_advance"]):
            self._advance_later(invoice)
        return invoice

    def pay_invoice(self, req, in_id: str):
        p = self._params(req, {"payment_method", "off_session"})
        return self._pay(self._get(req, "invoice", in_id, "invoice"), p.get("payment_method"), present=False)

    def _pay(self, invoice: dict, pm: str | None, *, present: bool) -> dict:
        if invoice["status"] == "draft":
            self._finalize(invoice)
        if invoice["status"] != "open":
            raise invalid(f"Invoice is already {invoice['status']}", code="invoice_already_paid")
        self._charge_invoice(invoice, pm or self._card_for(invoice), present=present)
        self._recovered(invoice)
        return invoice

    def void_invoice(self, req, in_id: str):
        self._params(req, set())
        invoice = self._get(req, "invoice", in_id, "invoice")
        if invoice["status"] != "open":
            raise invalid("You can only pass in open invoices. This invoice isn't open.")
        invoice.update(status="void", amount_remaining=0, next_payment_attempt=None)
        invoice["status_transitions"]["voided_at"] = self.clock.now()
        self._event("invoice.voided", invoice)
        return invoice

    def create_invoice_item(self, req):
        p = self._params(req, {"customer", "amount", "currency", "description", "invoice", "period", "subscription"})
        customer = self._get(req, "customer", self._required(p, "customer"), "customer")
        amount = self._int(p, "amount", required=True)
        currency = self._required(p, "currency").lower()
        invoice = None
        if in_id := p.get("invoice"):
            invoice = self._get(req, "invoice", in_id, "invoice")
            if invoice["status"] != "draft":
                raise invalid("This invoice is no longer editable", "invoice", "invoice_not_editable")
            if invoice["customer"] != customer["id"]:
                raise invalid("The invoice belongs to a different customer.", "invoice")
        now = self.clock.now()
        period = p.get("period") or {}
        start, end = int(period.get("start", now)), int(period.get("end", now))
        line = self._line(amount, p.get("description") or "Invoice item", start, end)
        item = self._new_item(customer, line, None, currency=currency, metadata=self._metadata(p))
        if invoice:
            self._attach_item(item, invoice)
            self._event("invoice.updated", invoice)
        return item

    def get_invoice_item(self, req, ii_id: str):
        return self._get(req, "invoiceitem", ii_id, "invoiceitem")

    def list_invoice_items(self, req):
        items = self.store.all("invoiceitem")
        if req.params.get("pending") is not None:
            items = [i for i in items if (i["invoice"] is None) == self._bool(req.params, "pending")]
        return self._list(req, items, "/v1/invoiceitems", {"customer": "customer", "invoice": "invoice"})

    def _new_item(self, customer, line, subscription, *, currency: str | None = None, metadata: dict | None = None):
        item = {
            "id": self.store.new_id("ii"),
            "object": "invoiceitem",
            "amount": line["amount"],
            "currency": currency or subscription["currency"],
            "customer": customer["id"],
            "date": self.clock.now(),
            "created": self.clock.now(),
            "description": line["description"],
            "invoice": None,
            "livemode": False,
            "metadata": metadata or {},
            "period": line["period"],
            "proration": subscription is not None,
            "quantity": 1,
            "_line": line,
            "_account": None,
        }
        self.store.add("invoiceitem", item)
        self._event("invoiceitem.created", item)
        return item

    def _attach_item(self, item: dict, invoice: dict) -> None:
        item["invoice"] = invoice["id"]
        self._add_line(invoice, item["_line"])

    def _take_pending_items(self, invoice: dict) -> None:
        for item in self.store.all("invoiceitem"):
            if item["customer"] == invoice["customer"] and item["invoice"] is None:
                self._attach_item(item, invoice)

    # ---- customer portal -------------------------------------------------------------------

    def create_portal_configuration(self, req):
        p = self._params(req, {"features", "business_profile", "default_return_url", "name"})
        if not p.get("features"):
            raise StripeError(400, "Missing required param: features.", code="parameter_missing", param="features")
        configuration = {
            "id": self.store.new_id("bpc"),
            "object": "billing_portal.configuration",
            "active": True,
            "business_profile": p.get("business_profile") or {},
            "created": self.clock.now(),
            "default_return_url": p.get("default_return_url"),
            "features": p["features"],
            "is_default": False,
            "livemode": False,
            "metadata": self._metadata(p),
            "_account": None,
        }
        return self.store.add("billing_portal.configuration", configuration)

    def list_portal_configurations(self, req):
        items = self.store.all("billing_portal.configuration")
        if req.params.get("active") is not None:
            items = [i for i in items if i["active"] == self._bool(req.params, "active")]
        return self._list(req, items, "/v1/billing_portal/configurations")

    def create_portal_session(self, req):
        p = self._params(req, {"customer", "return_url", "configuration", "flow_data", "locale"})
        customer = self._get(req, "customer", self._required(p, "customer"), "customer")
        if conf := p.get("configuration"):
            self._get(req, "billing_portal.configuration", conf, "configuration")
        session_id = self.store.new_id("bps")
        session = {
            "id": session_id,
            "object": "billing_portal.session",
            "configuration": p.get("configuration"),
            "created": self.clock.now(),
            "customer": customer["id"],
            "livemode": False,
            "return_url": p.get("return_url"),
            "url": f"{self.config.base_url}/_fake/portal/{session_id}",
            "_account": None,
        }
        return self.store.add("billing_portal.session", session)

    def replace_card(self, session_id: str, card: str) -> dict:
        """The customer saves another card in the portal; every subscription then uses it."""
        session = self.store.get(session_id, "billing_portal.session")
        if session is None:
            raise invalid("This page has expired. Go back and start again.")
        customer = self.store.objects[session["customer"]]
        pm = self._attach_card(customer, card)
        customer["invoice_settings"]["default_payment_method"] = pm
        self._event("customer.updated", customer)
        for subscription in self.store.all("subscription"):
            if subscription["customer"] == customer["id"] and subscription["status"] not in ENDED:
                previous = {"default_payment_method": subscription["default_payment_method"]}
                subscription["default_payment_method"] = pm
                self._event("customer.subscription.updated", subscription, previous=previous)
        return customer

    def pay_hosted_invoice(self, in_id: str, card: str) -> dict:
        """The customer pays an open invoice on its page, with a card they type in."""
        invoice = self.store.get(in_id, "invoice")
        if invoice is None:
            raise invalid("There is no such invoice.")
        pm = self._attach_card(self.store.objects[invoice["customer"]], card)
        return self._pay(invoice, pm, present=True)
