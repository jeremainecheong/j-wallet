// The docs' table of contents and what its search looks through.
import { slugify } from "./slug";
import { events, tags } from "./spec";

export type DocLink = { href: string; label: string };
export type DocSection = { title: string; links: DocLink[] };
export type SearchEntry = { href: string; label: string; detail: string; words: string };

const GUIDES = [
  { href: "/docs", label: "Overview", words: "introduction start" },
  { href: "/docs/quickstart", label: "Quickstart", words: "first payment api key sandbox order checkout" },
  { href: "/docs/payment-links", label: "Payment links", words: "sell share qr code poster tip jar donation no code guest" },
  { href: "/docs/subscriptions", label: "Subscriptions", words: "membership monthly pass recurring renew plan trial cancel pause dunning retry" },
  { href: "/docs/website", label: "On your website", words: "buy button embed snippet pop-up popup checkout html wordpress squarespace wix shopify csp content security policy" },
  { href: "/docs/woocommerce", label: "WooCommerce", words: "wordpress plugin cart shop checkout refund dispute download" },
  { href: "/docs/invoices", label: "Invoices and quotes", words: "bill customer due date reminder deposit part payment overdue pdf tax" },
  { href: "/docs/webhooks", label: "Webhooks", words: "events signature verify secret retry endpoint" },
  { href: "/docs/testing", label: "Test cards", words: "sandbox decline dispute 3-d secure pm_card_visa" },
  { href: "/docs/libraries", label: "Client libraries", words: "sdk typescript node python ruby install" },
];

const BASICS = [
  { href: "/docs/api", label: "How the API works", words: "authentication api key versioning paging pagination amounts rate limit" },
  { href: "/docs/errors", label: "Errors and retries", words: "error code idempotency key 400 401 404 409 429 503" },
  { href: "/docs/events", label: "Event types", words: "webhook payload" },
];

const link = ({ href, label }: DocLink) => ({ href, label });

export const sections: DocSection[] = [
  { title: "Get started", links: GUIDES.map(link) },
  { title: "API", links: BASICS.map(link) },
  { title: "Reference", links: tags.map((tag) => ({ href: `/docs/api/${tag.slug}`, label: tag.name })) },
];

export const searchIndex: SearchEntry[] = [
  ...[...GUIDES, ...BASICS].map((page) => ({ ...link(page), detail: "Page", words: page.words })),
  ...tags.flatMap((tag) =>
    tag.operations.map((op) => ({
      href: `/docs/api/${tag.slug}#${op.slug}`,
      label: op.summary,
      detail: `${op.verb.toUpperCase()} ${op.path}`,
      words: [tag.name, op.sdk.resource, op.sdk.method, op.description, ...[...op.queryFields, ...op.bodyFields].map((field) => field.name)].join(" "),
    })),
  ),
  ...events.map((event) => ({ href: `/docs/events#${slugify(event.type)}`, label: event.type, detail: "Event", words: event.description })),
];
