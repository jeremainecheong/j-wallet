"""Run the fake: ``python -m stripe_fake`` or ``stripe-fake``. Settings come from flags or env vars."""

import argparse
import logging
import os
import signal
from pathlib import Path

from .api import Config
from .server import FakeStripe, runtime_facts


def main(argv: list[str] | None = None) -> None:
    env = os.environ.get
    p = argparse.ArgumentParser(prog="stripe-fake", description=__doc__)
    p.add_argument("--host", default=env("STRIPE_FAKE_HOST", "127.0.0.1"))
    p.add_argument("--port", type=int, default=int(env("STRIPE_FAKE_PORT", "12111")))
    p.add_argument("--public-url", default=env("STRIPE_FAKE_PUBLIC_URL"), help="base URL used in account links")
    p.add_argument("--seed", default=env("STRIPE_FAKE_SEED"), help="fixed seed for repeatable ids (default: random)")
    p.add_argument("--webhook-url", default=env("STRIPE_FAKE_WEBHOOK_URL", "http://localhost:4010/stripe/webhooks"))
    p.add_argument("--webhook-secret", default=env("STRIPE_WEBHOOK_SECRET", "whsec_jwallet_fake"))
    p.add_argument("--connect-webhook-url", default=env("STRIPE_FAKE_CONNECT_WEBHOOK_URL"))
    p.add_argument("--settlement-days", type=int, default=int(env("STRIPE_FAKE_SETTLEMENT_DAYS", "2")))
    p.add_argument("--payout-days", type=int, default=int(env("STRIPE_FAKE_PAYOUT_DAYS", "2")))
    p.add_argument("--instant-payout-seconds", type=int, default=int(env("STRIPE_FAKE_INSTANT_PAYOUT_SECONDS", "20")))
    platform_funds = int(env("STRIPE_FAKE_PLATFORM_FUNDS", "10000000"))
    p.add_argument("--platform-funds", type=int, default=platform_funds, help="the platform's own USD cents at Stripe")
    p.add_argument("--state-file", default=env("STRIPE_FAKE_STATE_FILE"), help="keep everything here across restarts")
    p.add_argument("--rate-limit", type=int, default=None, help="max /v1 requests per second (the sandbox allows 25)")
    p.add_argument("--lenient", action="store_true", help="ignore unknown parameters instead of rejecting them")
    p.add_argument("--verbose", action="store_true")
    args = p.parse_args(argv)

    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO, format="%(asctime)s %(name)s %(message)s"
    )
    config = Config(
        seed=args.seed or None,
        base_url=args.public_url or f"http://localhost:{args.port}",
        settlement_days=args.settlement_days,
        payout_days=args.payout_days,
        instant_payout_seconds=args.instant_payout_seconds,
        rate_limit_per_second=args.rate_limit,
        strict_params=not args.lenient,
    )
    fake = FakeStripe(
        host=args.host,
        port=args.port,
        config=config,
        webhook_url=args.webhook_url or None,
        webhook_secret=args.webhook_secret,
        connect_webhook_url=args.connect_webhook_url,
        state_file=Path(args.state_file) if args.state_file else None,
    )
    if args.platform_funds and not fake.restored:
        with fake.api.lock:
            fake.api.add_balance_transaction({"type": "topup", "amount": args.platform_funds})
    facts = runtime_facts()
    log = logging.getLogger("stripe_fake")
    log.info("listening on %s, webhooks to %s, runtime %s", fake.url, args.webhook_url or "nowhere", facts)
    if facts["free_threaded_build"] and facts["gil_enabled"]:
        log.warning("free-threaded build but the GIL is ON; something re-enabled it")
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    try:
        fake.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        fake.webhooks.stop()
        fake.save()


if __name__ == "__main__":
    main()
