# Drawings

The drawings in these docs are Python, so a change to one can be reviewed like any other. Each is made for light and dark
pages, with the logos of what jwallet is built on and the app's own icons and typeface. Lettering becomes outlines, because GitHub blocks fonts in images.

```sh
pip install -r docs/drawings/requirements.txt
python3 docs/drawings/build.py            # all of them, into docs/images
python3 docs/drawings/build.py system     # one
```

- `kit.py` holds the inks and pens: boxes, arrows, lettering and icons. Sage and the greys are the app's own, from `web/app/globals.css`.
  Everything of ours is sage: our icons, step numbers and bars. Blue is a request, plum an event, ochre something that only reads. Oracle, AWS,
  Docker and Kubernetes keep their own colours.
- `tech.py` adds what architecture diagrams need: a `node` with a logo, a `group` for a network or a machine, and a `wire` whose colour says what
  travels along it: solid for a request, dashed for an event, dotted for something that only reads. `key` adds the legend, and comes last. While building, it names words that overlap and lines that run through something.
- `readme.py` has the nine diagrams of the main README, in `docs/images/readme`. Each says one thing, in words large enough for a phone, and the dots
  that travel along its lines stay away for people who ask for less motion. The detailed versions are on the docs pages.
- Titles use jwallet's own typeface, set at `HEAD_FONT` in `kit.py`; small words stay in Hanken Grotesk. The logo comes from `web/components/shell/logo-paths.ts`.
- `logos/` has the logos, with [where they come from](logos/README.md).
- Every other file is one drawing. `ALT` describes it for people who cannot see it; keep it true.
- `speed.py` reads its numbers from [the scorecard](../scorecard.md), and `books.py` refuses rows that do not add up to
  zero. Run `build.py` after changing either.
- `photos.mjs` photographs the running demo and makes the README's pictures. How to run it is in the file.
- `hero.py` puts our name on the homepage's picture of the wallet, for the top of the README.
- `docs/images/objects` are small copies of the leather objects in `web/public/art/objects`.

To show one on a page, use both versions and say in words what it shows:

```html
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/system-dark.svg">
  <img src="docs/images/system-light.svg" width="100%" alt="The architecture of jwallet. Customers, shops and staff reach the Next.js website through an HTTPS proxy; a shop's own server calls the REST API. Both end at edge_api on Rails, which keeps rate limits and sessions in Redis and calls core over gRPC. Core, in Ruby, is the only service that moves money and writes to CockroachDB. Temporal runs the long-running workflows: the orchestrator reports to core, and stripe_bridge is the only service that calls Stripe. Changefeeds publish committed changes to Kafka, with schemas checked by a registry. From there webhook_dispatcher notifies shops' servers, mailer notifies customers, a feed fills ClickHouse for the shops' reports, and Flink detects fraud across payments. Another process adds every entry to a signed log, and Spark and Iceberg keep the full history in a data lake. Monitoring uses OpenTelemetry, Prometheus, Loki, Tempo, Pyroscope and Grafana. On Kubernetes, Istio encrypts traffic between services, Vault issues database credentials that last an hour, KEDA scales workers with their queues, and Argo Rollouts runs canary releases.">
</picture>
```
