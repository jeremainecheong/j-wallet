import { existsSync } from "node:fs";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { highlight } from "./highlight";
import { LANGUAGES } from "./languages";
import { searchIndex, sections } from "./nav";
import { samplesFor } from "./samples";
import { search } from "./search";
import { events, operationById, operations, tags } from "./spec";

describe("API description", () => {
  it("puts every operation on exactly one reference page, with its own anchor", () => {
    expect(tags.flatMap((tag) => tag.operations)).toHaveLength(operations.length);
    for (const tag of tags) {
      expect(tag.operations.length).toBeGreaterThan(0);
      expect(new Set(tag.operations.map((op) => op.slug)).size).toBe(tag.operations.length);
    }
  });

  it("documents every parameter and shows a full answer", () => {
    for (const op of operations) {
      for (const field of [...op.pathFields, ...op.queryFields, ...op.bodyFields]) expect(field.description, `${op.id} ${field.name}`).not.toBe("");
      const example = op.responseExample as Record<string, unknown>;
      for (const field of op.responseFields.filter((f) => f.required)) expect(example, op.id).toHaveProperty(field.name);
    }
    expect(operationById("createOrder").responseExample).toMatchObject({ object: "order", checkout_url: expect.stringContaining("http") });
  });

  it("shows each event with its data", () => {
    const completed = events.find((event) => event.type === "order.completed")!;
    expect(completed.example).toMatchObject({ type: "order.completed", data: { order: { object: "order" } } });
    expect(completed.fields.find((field) => field.name === "order")!.children.length).toBeGreaterThan(0);
  });
});

describe("samples", () => {
  it("writes every operation in every language", () => {
    for (const op of operations) {
      const samples = samplesFor(op);
      for (const { id } of LANGUAGES) expect(samples[id], `${op.id} ${id}`).not.toMatch(/undefined|\[object|\{id\}/);
    }
  });

  it("follows each library's own style", () => {
    const refund = samplesFor(operationById("createRefund"));
    expect(refund.typescript).toBe('const refund = await jwallet.refunds.create(orderId, {\n  amount: 1000,\n  reason: "Item arrived damaged",\n});');
    expect(refund.python).toBe('refund = jwallet.refunds.create(\n    order_id,\n    amount=1000,\n    reason="Item arrived damaged",\n)');
    expect(refund.ruby).toBe('refund = jwallet.refunds.create(\n  order_id,\n  amount: 1000,\n  reason: "Item arrived damaged"\n)');
    const list = samplesFor(operationById("listOrders"));
    expect(list.typescript).toBe("const orders = await jwallet.orders.list({ limit: 3 });");
    expect(list.curl).toContain("/v1/orders?limit=3 \\\n");
    expect(samplesFor(operationById("captureOrder")).curl).toMatch(/^curl -X POST /);
  });
});

describe("highlight", () => {
  it("keeps the text and marks its parts", () => {
    const code = 'const url = "https://a.example"; // a note\nreturn 42;';
    const tokens = highlight(code, "typescript");
    expect(tokens.map((t) => t.text).join("")).toBe(code);
    expect(tokens.filter((t) => t.kind !== "plain").map((t) => [t.kind, t.text])).toEqual([
      ["keyword", "const"],
      ["string", '"https://a.example"'],
      ["comment", "// a note"],
      ["keyword", "return"],
      ["number", "42"],
    ]);
  });
});

describe("navigation and search", () => {
  it("links only to pages that exist", () => {
    const resources = tags.map((tag) => `/docs/api/${tag.slug}`);
    for (const { href } of sections.flatMap((section) => section.links)) {
      const page = path.join(process.cwd(), "app/(docs)", href, "page.tsx");
      expect(resources.includes(href) || existsSync(page), href).toBe(true);
    }
  });

  it("puts matches in the title first and needs every word", () => {
    expect(search(searchIndex, "refund order")[0].label).toBe("Refund an order");
    expect(search(searchIndex, "signature")[0].href).toBe("/docs/webhooks");
    expect(search(searchIndex, "dispute evidence").map((entry) => entry.label)).toContain("Answer a dispute");
    expect(search(searchIndex, "refund zebra")).toEqual([]);
    expect(search(searchIndex, " ")).toHaveLength(8);
  });
});
