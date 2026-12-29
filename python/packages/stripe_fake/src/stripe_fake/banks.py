"""US bank accounts: linking one with a SetupIntent, and the debits (ACH) made from it.

A debit is `processing` for four business days, then succeeds or fails. Stripe books its balance transaction
when it is submitted and a second one that undoes it when the bank says no. A bank can still take the money
back after that; Stripe reports it as a dispute that is lost from the start.
"""

import calendar
import hashlib
from collections.abc import Callable
from datetime import UTC, date, datetime, timedelta

from .errors import StripeError, invalid, missing
from .store import render

BUSINESS_DAYS = 4
CUTOFF_HOUR = 21  # US Eastern
ARRIVES_AT_HOUR = 14  # UTC, a US morning
FEE_BPS, FEE_CAP = 80, 500

# Stripe's test tokens. The banks are invented; Stripe calls all of them STRIPE TEST BANK.
# token: bank name, last4, account type, what its debits do
BANK_BEHAVIOUR: dict[str, tuple[str, str, str, str | None]] = {
    "pm_usBankAccount_success": ("Harbor Bank", "6789", "checking", None),
    "pm_usBankAccount_insufficientFunds": ("Fieldstone Credit Union", "2227", "checking", "fail:insufficient_funds"),
    "pm_usBankAccount_accountClosed": ("Oakline Savings", "1113", "savings", "fail:account_closed"),
    "pm_usBankAccount_noAccount": ("Oakline Savings", "1116", "checking", "fail:no_account"),
    "pm_usBankAccount_debitNotAuthorized": ("Harbor Bank", "3335", "checking", "fail:debit_not_authorized"),
    "pm_usBankAccount_dispute": ("Northgate Bank", "5559", "checking", "dispute"),
    "pm_usBankAccount_processing": ("Northgate Bank", "0009", "checking", "stuck"),
    "pm_usBankAccount_riskLevelHighest": ("Harbor Bank", "4954", "checking", "refuse:charge_exceeds_source_limit"),
    "pm_usBankAccount_weeklyLimitExceeded": ("Harbor Bank", "7771", "checking", "refuse:charge_exceeds_weekly_limit"),
    "pm_usBankAccount_failMicrodeposits": ("Oakline Savings", "6661", "checking", "unconfirmed"),
}
FAILURE_MESSAGES = {
    "insufficient_funds": "The customer's account has insufficient funds to cover this payment.",
    "account_closed": "The customer's bank account has been closed.",
    "no_account": "The customer's bank account could not be located.",
    "debit_not_authorized": "The customer has notified their bank that this payment was unauthorized.",
}
# What Stripe calls a late return, as a dispute reason.
DISPUTE_REASONS = {
    "insufficient_funds": "insufficient_funds",
    "account_closed": "bank_cannot_process",
    "no_account": "incorrect_account_details",
    "debit_not_authorized": "debit_not_authorized",
}


def _nth(year: int, month: int, weekday: int, nth: int) -> date:
    days = [date(year, month, d) for d in range(1, calendar.monthrange(year, month)[1] + 1)]
    return [d for d in days if d.weekday() == weekday][nth]


def bank_open(day: date) -> bool:
    """Weekdays, except the Federal Reserve's holidays (a Sunday one is kept on Monday)."""
    if day.weekday() >= 5:
        return False
    fixed = [date(day.year, m, d) for m, d in ((1, 1), (6, 19), (7, 4), (11, 11), (12, 25))]
    fixed = [d + timedelta(days=1) if d.weekday() == 6 else d for d in fixed]
    floating = [_nth(day.year, *rule) for rule in
                ((1, 0, 2), (2, 0, 2), (5, 0, -1), (9, 0, 0), (10, 0, 1), (11, 3, 3))]  # fmt: skip
    return day not in fixed and day not in floating


def arrival(unix: int) -> int:
    """When a debit submitted now has been paid: the fourth business day after it."""
    utc = datetime.fromtimestamp(unix, UTC)
    summer = datetime(utc.year, 3, _nth(utc.year, 3, 6, 1).day, 7, tzinfo=UTC)
    winter = datetime(utc.year, 11, _nth(utc.year, 11, 6, 0).day, 6, tzinfo=UTC)
    eastern = utc - timedelta(hours=4 if summer <= utc < winter else 5)
    day, left = eastern.date(), BUSINESS_DAYS
    if not bank_open(day) or eastern.hour >= CUTOFF_HOUR:
        left += 1
    while left:
        day += timedelta(days=1)
        left -= bank_open(day)
    return calendar.timegm((day.year, day.month, day.day, ARRIVES_AT_HOUR, 0, 0))


class BankApi:
    """Mixed into StripeApi, which provides the store, clock, events and parameter helpers."""

    def bank_routes(self, r: Callable) -> None:
        r("POST", r"/v1/setup_intents", self.create_setup_intent)
        r("GET", r"/v1/setup_intents/(seti_\w+)", self.get_setup_intent)

    # ---- payment methods -------------------------------------------------------------------

    def _bank(self, pm: str) -> tuple[str, str, str, str | None] | None:
        """The bank account behind a PaymentMethod or a test token; None for a card."""
        saved = self.store.get(pm, "payment_method")
        return BANK_BEHAVIOUR.get(saved["_template"] if saved else pm)

    def _bank_payment_method(self, pm_id: str, template: str, customer: str | None) -> dict:
        name, last4, account_type, _ = BANK_BEHAVIOUR[template]
        # Stripe gives every use of a test token one fingerprint. Here each customer's is their own account,
        # so that unrelated people testing with the same token do not look like one shared account.
        fingerprint = hashlib.blake2b(f"{customer}:{template}".encode(), digest_size=8).hexdigest()
        return {
            "id": pm_id,
            "object": "payment_method",
            "billing_details": {"address": None, "email": None, "name": None, "phone": None},
            "created": self.clock.now(),
            "customer": customer,
            "livemode": False,
            "metadata": {},
            "type": "us_bank_account",
            "us_bank_account": {
                "account_holder_type": "individual",
                "account_type": account_type,
                "bank_name": name,
                "financial_connections_account": None,
                "fingerprint": fingerprint,
                "last4": last4,
                "routing_number": "110000000",
            },
            "_template": template,
            "_account": None,
        }

    # ---- setup intents ---------------------------------------------------------------------

    def create_setup_intent(self, req):
        p = self._params(
            req,
            {"customer", "payment_method", "payment_method_types", "confirm", "mandate_data", "usage", "description",
             "payment_method_options", "return_url"},
        )  # fmt: skip
        customer = self._get(req, "customer", self._required(p, "customer"), "customer")
        pm_id = self._required(p, "payment_method")
        if not self._bank(pm_id) or p.get("payment_method_types") != ["us_bank_account"]:
            raise invalid("The fake sets up us_bank_account PaymentMethods only.", "payment_method")
        if not self._bool(p, "confirm") or not (p.get("mandate_data") or {}).get("customer_acceptance"):
            raise invalid("Confirm with mandate_data[customer_acceptance]: a debit needs a mandate.", "mandate_data")
        self._known_payment_method(pm_id, customer["id"])
        confirmed = self._bank(pm_id)[3] != "unconfirmed"
        saved = self.store.get(pm_id, "payment_method")
        if saved is None:
            saved = self._bank_payment_method(self.store.new_id("pm"), pm_id, customer["id"])
            self.store.add("payment_method", saved)
        if confirmed:
            saved["customer"] = customer["id"]
            self._event("payment_method.attached", saved)
        setup = self.store.add(
            "setup_intent",
            {
                "id": self.store.new_id("seti"),
                "object": "setup_intent",
                "created": self.clock.now(),
                "customer": customer["id"],
                "description": p.get("description"),
                "last_setup_error": None,
                "livemode": False,
                "mandate": self.store.new_id("mandate") if confirmed else None,
                "metadata": self._metadata(p),
                "next_action": None if confirmed else {"type": "verify_with_microdeposits"},
                "payment_method": saved["id"],
                "payment_method_types": ["us_bank_account"],
                "status": "succeeded" if confirmed else "requires_action",
                "usage": p.get("usage", "off_session"),
                "_account": None,
            },
        )
        self._event("setup_intent.created", setup)
        self._event("setup_intent.succeeded" if confirmed else "setup_intent.requires_action", setup)
        return setup

    def get_setup_intent(self, req, seti_id: str):
        return self._get(req, "setup_intent", seti_id, "setup_intent")

    # ---- debits ----------------------------------------------------------------------------

    def _debit(self, pi: dict) -> None:
        """Confirming a PaymentIntent with a bank account."""
        pm = self.store.get(pi["payment_method"], "payment_method")
        if "us_bank_account" not in pi["payment_method_types"]:
            raise invalid("This PaymentIntent does not take us_bank_account.", "payment_method")
        if pm is None or not pm["customer"]:
            raise invalid("A bank account needs a mandate first: confirm a SetupIntent with it.", "payment_method")
        if pi["capture_method"] == "manual":
            raise invalid("Bank payments cannot be captured later.", "capture_method")
        behaviour = self._bank(pm["id"])[3] or ""
        now = self.clock.now()
        done = arrival(now)
        refused = behaviour.removeprefix("refuse:") if behaviour.startswith("refuse:") else None
        charge = self.store.add(
            "charge",
            {
                "id": self.store.new_id("py"), "object": "charge", "amount": pi["amount"],
                "amount_captured": 0 if refused else pi["amount"], "amount_refunded": 0, "balance_transaction": None,
                "captured": not refused, "created": now, "currency": pi["currency"], "customer": pi["customer"],
                "description": pi["description"], "disputed": False, "failure_code": refused, "failure_message": None,
                "livemode": False, "metadata": dict(pi["metadata"]), "paid": False, "payment_intent": pi["id"],
                "payment_method": pm["id"],
                "payment_method_details": {"type": "us_bank_account", "us_bank_account": dict(pm["us_bank_account"])},
                "refunded": False, "status": "failed" if refused else "pending",
                "transfer_group": pi["transfer_group"], "_behaviour": behaviour, "_transferred": 0, "_account": None,
            },
        )  # fmt: skip
        pi.update(latest_charge=charge["id"], next_action=None)
        if refused:
            self._debit_failed(pi, charge, refused)
            error = pi["last_payment_error"]
            raise StripeError(
                402, error["message"], type="card_error", code=refused, extra={"payment_intent": render(pi)}
            )
        fee = min((pi["amount"] * FEE_BPS + 5_000) // 10_000, FEE_CAP)
        bt = self._bt(
            None, "payment", pi["amount"], pi["currency"], charge["id"], fee=fee, available_on=done, category="charge"
        )
        charge["balance_transaction"] = bt["id"]
        pi["status"] = "processing"
        self._event("charge.pending", charge)
        self._event("payment_intent.processing", pi)
        if behaviour.startswith("fail:"):
            self.store.at(done, "_bounce", pi["id"], behaviour.removeprefix("fail:"))
        elif behaviour != "stuck":
            self.store.at(done, "_clear", pi["id"])

    def _debit_failed(self, pi: dict, charge: dict, code: str) -> None:
        message = FAILURE_MESSAGES.get(code, "The bank payment was refused.")
        charge.update(status="failed", paid=False, failure_code=code, failure_message=message)
        pi["status"] = "requires_payment_method"
        pi["last_payment_error"] = {
            "charge": charge["id"],
            "code": code,
            "message": message,
            "payment_method": {"id": pi["payment_method"], "object": "payment_method", "type": "us_bank_account"},
            "type": "invalid_request_error",
        }
        self._event("charge.failed", charge)
        self._event("payment_intent.payment_failed", pi)

    def _clear(self, pi_id: str) -> None:
        pi = self.store.objects[pi_id]
        if pi["status"] != "processing":
            return
        self._current = None
        charge = self.store.objects[pi["latest_charge"]]
        charge.update(status="succeeded", paid=True)
        pi.update(status="succeeded", amount_received=pi["amount"])
        self._event("charge.succeeded", charge)
        self._event("payment_intent.succeeded", pi)
        if charge["_behaviour"] == "dispute":
            self.store.at(self.clock.now() + 86_400, "_take_back", pi_id, "debit_not_authorized")

    def _bounce(self, pi_id: str, code: str) -> None:
        pi = self.store.objects[pi_id]
        if pi["status"] != "processing":
            return
        self._current = None
        charge = self.store.objects[pi["latest_charge"]]
        paid = self.store.objects[charge["balance_transaction"]]
        self._bt(
            None,
            "payment_failure_refund",
            -paid["amount"],
            paid["currency"],
            charge["id"],
            fee=-paid["fee"],
            available_on=max(paid["available_on"], self.clock.now()),
        )
        charge.update(captured=False, amount_captured=0)
        self._debit_failed(pi, charge, code)

    def _take_back(self, pi_id: str, code: str) -> None:
        """The bank returned a payment after it had succeeded."""
        self._current = None
        charge = self.store.objects[self.store.objects[pi_id]["latest_charge"]]
        dispute = self._open_dispute(charge, DISPUTE_REASONS.get(code, "general"), charge["amount"])
        self.resolve_dispute(dispute["id"], won=False)

    def finish_debit(self, pi_id: str, code: str | None) -> dict:
        """Test control: the bank answers now. Without a code it pays; with one it returns the money, also
        when it had paid before."""
        pi = self.store.get(pi_id, "payment_intent")
        if pi is None:
            raise missing("payment_intent", pi_id)
        if pi["status"] == "processing":
            bt = self.store.objects[self.store.objects[pi["latest_charge"]]["balance_transaction"]]
            bt["available_on"] = min(bt["available_on"], self.clock.now())
            bt["status"] = "available"
            if code:
                self._bounce(pi_id, code)
            else:
                self._clear(pi_id)
        elif pi["status"] == "succeeded" and code and self._bank(pi["payment_method"]):
            self._take_back(pi_id, code)
        else:
            raise self._unexpected_state(pi, "settle")
        return pi
