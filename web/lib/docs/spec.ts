// Reads the published API description (public/openapi.json, generated from
// ruby/edge_api/openapi/v1.yaml) into the shapes the reference pages show.
// Server only: pages import what they need and send HTML.
import document from "@/public/openapi.json";
import { slugify } from "./slug";

type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
type Raw = Record<string, unknown>;

export type Field = {
  name: string;
  type: string;
  required: boolean;
  description: string;
  values: string[];
  defaultValue?: string;
  children: Field[];
};

export type Operation = {
  id: string;
  /** Anchor on the reference page. */
  slug: string;
  verb: "get" | "post";
  path: string;
  tag: string;
  summary: string;
  description: string;
  sdk: { resource: string; method: string };
  pathFields: Field[];
  queryFields: Field[];
  bodyFields: Field[];
  bodyExample: Record<string, Json> | null;
  takesIdempotencyKey: boolean;
  responseFields: Field[];
  responseExample: Json;
  /** Error responses: status and what it means. */
  errors: { status: string; description: string }[];
};

export type Tag = { name: string; slug: string; description: string; operations: Operation[] };
export type EventType = { type: string; description: string; fields: Field[]; example: Json };

const root = document as unknown as Raw & { components: { schemas: Record<string, Raw> }; paths: Record<string, Record<string, Raw>> };

function resolve(node: Raw): Raw {
  const ref = node.$ref as string | undefined;
  if (!ref) return node;
  const found = ref
    .slice(2)
    .split("/")
    .reduce<unknown>((at, key) => (at as Raw)[key], root) as Raw;
  // A description beside the $ref is about this use of it, so it wins.
  return { ...resolve(found), ...(node.description ? { description: node.description } : {}) };
}

function typeName(schema: Raw): string {
  if ("const" in schema) return "string";
  const types = ([] as string[]).concat((schema.type as string | string[] | undefined) ?? "string");
  return types
    .map((type) => {
      if (type !== "array") return type;
      const items = resolve((schema.items as Raw) ?? {});
      return `array of ${typeName(items)}s`;
    })
    .join(" or ");
}

const DEEPEST = 4;

export function fieldsOf(given: Raw, depth = 0): Field[] {
  const schema = resolve(given);
  const required = (schema.required as string[] | undefined) ?? [];
  return Object.entries((schema.properties as Record<string, Raw> | undefined) ?? {}).map(([name, raw]) =>
    fieldOf(name, raw, required.includes(name), depth),
  );
}

function fieldOf(name: string, raw: Raw, required: boolean, depth: number): Field {
  const field = resolve(raw);
  const nested = field.items ? resolve(field.items as Raw) : field;
  const values = "const" in field ? [field.const] : ((nested.enum as unknown[] | undefined) ?? []);
  return {
    name,
    type: typeName(field),
    required,
    description: (field.description as string | undefined) ?? "",
    values: values.filter((value) => value !== null).map(String),
    ...(field.default !== undefined ? { defaultValue: String(field.default) } : {}),
    children: nested.properties && depth < DEEPEST ? fieldsOf(nested, depth + 1) : [],
  };
}

const UUID = "0d4c1f5e-7a52-4a0e-9b0b-3f1f0a4f6c11";

/** The schema's own example, or one put together from its fields' examples. */
export function exampleOf(given: Raw, name = ""): Json {
  const schema = resolve(given);
  if (schema.example !== undefined) return schema.example as Json;
  if ("const" in schema) return schema.const as Json;
  if (schema.enum) return (schema.enum as Json[])[0];
  const type = ([] as string[]).concat((schema.type as string | string[] | undefined) ?? "string")[0];
  if (type === "object") {
    const required = (schema.required as string[] | undefined) ?? [];
    const entries = Object.entries((schema.properties as Record<string, Raw> | undefined) ?? {});
    return Object.fromEntries(entries.filter(([key]) => required.includes(key)).map(([key, value]) => [key, exampleOf(value, key)]));
  }
  if (type === "array") return [exampleOf(schema.items as Raw, name)];
  if (type === "boolean") return false;
  if (type === "integer") return /amount|minor/.test(name) ? 4200 : name === "created" ? 1798531200 : 1;
  if (schema.format === "uuid") return UUID;
  if (name === "currency") return "USD";
  return name === "merchant_reference" ? "order-1001" : name;
}

const json = (response: Raw) => ((response.content as Raw | undefined)?.["application/json"] as { schema: Raw } | undefined)?.schema;

function operation(verb: string, path: string, raw: Raw): Operation {
  const parameters = ((raw.parameters as Raw[] | undefined) ?? []).map(resolve);
  const inPlace = (place: string) =>
    parameters
      .filter((p) => p.in === place)
      .map((p) => fieldOf(p.name as string, { ...(p.schema as Raw), description: p.description }, p.required === true, 0));
  const responses = Object.entries(raw.responses as Record<string, Raw>).map(([status, response]) => ({ status, response: resolve(response) }));
  const success = responses.find(({ status }) => status.startsWith("2"))!;
  const schema = json(success.response)!;
  const body = (resolve((raw.requestBody as Raw | undefined) ?? {}).content as Raw | undefined)?.["application/json"] as
    | { schema: Raw; example?: Record<string, Json> }
    | undefined;
  let responseExample = exampleOf(schema);
  // Lists show their own URL, which only the operation knows.
  if (responseExample && typeof responseExample === "object" && "url" in responseExample && "data" in responseExample) {
    responseExample = { ...responseExample, url: path.replace("{id}", UUID) };
  }
  const id = raw.operationId as string;
  return {
    id,
    slug: slugify(raw.summary as string),
    verb: verb as Operation["verb"],
    path,
    tag: (raw.tags as string[])[0],
    summary: raw.summary as string,
    description: (raw.description as string | undefined) ?? "",
    sdk: raw["x-sdk"] as Operation["sdk"],
    pathFields: inPlace("path"),
    queryFields: inPlace("query"),
    bodyFields: body ? fieldsOf(body.schema) : [],
    bodyExample: body?.example ?? null,
    takesIdempotencyKey: parameters.some((p) => p.name === "Idempotency-Key"),
    responseFields: fieldsOf(schema),
    responseExample,
    errors: responses
      .filter(({ status }) => !status.startsWith("2"))
      .map(({ status, response }) => ({ status, description: response.description as string })),
  };
}

export const operations: Operation[] = Object.entries(root.paths).flatMap(([path, item]) =>
  Object.entries(item).map(([verb, raw]) => operation(verb, path, raw)),
);

export const tags: Tag[] = (root.tags as { name: string; description: string }[]).map(({ name, description }) => ({
  name,
  slug: slugify(name),
  description,
  operations: operations.filter((op) => op.tag === name),
}));

export const events: EventType[] = Object.entries(root["x-events"] as Record<string, { description: string; data: string; example: Json }>).map(
  ([type, { description, data, example }]) => {
    const schema = { $ref: `#/components/schemas/${data}` };
    return {
      type,
      description,
      fields: fieldsOf(schema),
      example: { id: UUID, object: "event", type, schema_version: 1, livemode: false, created: 1798531200, data: example },
    };
  },
);

/** Only what a list to choose from needs. */
export const eventChoices = events.map(({ type, description }) => ({ type, description }));

export const version = (root.info as { version: string }).version;
export const operationById = (id: string): Operation => {
  const found = operations.find((op) => op.id === id);
  if (!found) throw new Error(`no operation ${id} in openapi.json`);
  return found;
};
