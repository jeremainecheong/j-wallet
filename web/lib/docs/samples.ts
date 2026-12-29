// Writes the same call for curl and the three client libraries, from the API
// description, so a sample can not drift from the endpoint it shows.
import type { Language } from "./languages";
import type { Operation } from "./spec";

export type Samples = Record<Language, string>;

const BASE = "http://localhost:3001";
const camel = (name: string) => name.replace(/_(\w)/g, (_, letter: string) => letter.toUpperCase());

type Value = unknown;
const isObject = (value: Value): value is Record<string, Value> => typeof value === "object" && value !== null && !Array.isArray(value);

type Style = {
  key: (name: string) => string;
  open: string;
  close: string;
  word: (value: null | boolean) => string;
  // A comma after the last line of a list that is split over several.
  trailing: boolean;
};

const STYLES = {
  typescript: { key: (name) => `${name}: `, open: "{ ", close: " }", word: String, trailing: true },
  python: { key: (name) => `"${name}": `, open: "{", close: "}", word: (v) => (v === null ? "None" : v ? "True" : "False"), trailing: true },
  ruby: { key: (name) => `${name}: `, open: "{ ", close: " }", word: (v) => (v === null ? "nil" : String(v)), trailing: false },
} satisfies Record<Exclude<Language, "curl">, Style>;

function literal(value: Value, style: Style): string {
  if (typeof value === "string") return JSON.stringify(value);
  if (typeof value === "number") return String(value);
  if (Array.isArray(value)) return `[${value.map((item) => literal(item, style)).join(", ")}]`;
  if (isObject(value)) {
    const fields = Object.entries(value).map(([name, item]) => `${style.key(name)}${literal(item, style)}`);
    return `${style.open}${fields.join(", ")}${style.close}`;
  }
  return style.word(value as null | boolean);
}

/** On one line when it fits, else one argument a line. */
function call(head: string, args: string[], tail: string, trailing: boolean, width = 72): string {
  const line = `${head}${args.join(", ")}${tail}`;
  if (line.length <= width) return line;
  return `${head}\n${args.map((arg) => `  ${arg}`).join(",\n")}${trailing ? "," : ""}\n${tail}`;
}

function curl(op: Operation, id: string): string {
  const query = op.queryFields.some((field) => field.name === "limit") ? "?limit=3" : "";
  const lines = [`curl ${BASE}${op.path.replace("{id}", id).replace("{event_id}", "$EVENT_ID")}${query} \\`, `  -H "Authorization: Bearer $JWALLET_API_KEY"`];
  if (op.verb === "post") {
    if (!op.bodyExample) lines[0] = lines[0].replace("curl ", "curl -X POST ");
    if (op.takesIdempotencyKey) lines.push(`  -H "Idempotency-Key: a-key-of-your-own"`);
    if (op.bodyExample) lines.push(`  --json '${JSON.stringify(op.bodyExample).replace(/'/g, "'\\''")}'`);
  }
  return lines.map((line, i) => (i > 0 && i < lines.length - 1 ? `${line} \\` : line)).join("\n");
}

/** What the answer is called in a sample: "order", "refunds", "endpoint". */
function answerName({ sdk }: Operation): string {
  const { resource, method } = sdk;
  if (method === "retrieve_card_payment" || method === "confirm" || method === "capture" || method === "void") return "payment";
  if (method === "list_deliveries") return "deliveries";
  if (method === "list_transactions") return "transactions";
  if (["resend", "retrieve_delivery", "send_test"].includes(method)) return "delivery";
  if (method === "resend_failed") return "queued";
  if (method === "create_onboarding_link") return "link";
  const plural = resource === "webhook_endpoints" ? "endpoints" : resource;
  return method === "list" ? plural : plural.replace(/s$/, "");
}

export function samplesFor(op: Operation): Samples {
  const id = `${answerIdOwner(op)}_id`;
  const { resource, method } = op.sdk;
  const params = op.bodyExample ?? (op.queryFields.some((field) => field.name === "limit") ? { limit: 3 } : {});
  const hasId = op.path.includes("{id}");
  const second = op.path.includes("{event_id}");
  const name = answerName(op);

  const ts = STYLES.typescript;
  const fields = Object.entries(params).map(([key, value]) => `${ts.key(key)}${literal(value, ts)}`);
  const head = `const ${name} = await jwallet.${camel(resource)}.${camel(method)}(${hasId ? camel(id) : ""}${second ? ", eventId" : ""}`;
  const typescript = fields.length ? call(`${head}${hasId ? ", " : ""}{ `, fields, " });", true).replace(/\{ \n/, "{\n").replace(/\n \}\);$/, "\n});") : `${head});`;

  const keywords = (style: Style, separator: string) =>
    Object.entries(params).map(([key, value]) => `${key}${separator}${literal(value, style)}`);
  const python = call(
    `${name} = jwallet.${resource}.${method}(`,
    [...(hasId ? [id] : []), ...(second ? ["event_id"] : []), ...keywords(STYLES.python, "=")],
    ")",
    true,
  ).replace(/^ {2}/gm, "    ");
  const rubyArgs = [...(hasId ? [id] : []), ...(second ? ["event_id"] : []), ...keywords(STYLES.ruby, ": ")];
  const ruby = rubyArgs.length ? call(`${name} = jwallet.${resource}.${method}(`, rubyArgs, ")", false) : `${name} = jwallet.${resource}.${method}`;

  return { curl: curl(op, `$${id.toUpperCase()}`), typescript, python, ruby };
}

function answerIdOwner(op: Operation): string {
  if (op.path.startsWith("/v1/orders/")) return "order";
  return op.sdk.resource === "webhook_endpoints" ? "endpoint" : op.sdk.resource.replace(/s$/, "");
}
