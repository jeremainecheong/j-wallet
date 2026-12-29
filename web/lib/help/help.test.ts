import { existsSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { ARTICLES, linksIn, sections } from "./articles";
import { entry, searchHelp } from "./search";
import { TOPICS } from "./topics";

const entries = ARTICLES.map(entry);
const found = (query: string) => searchHelp(entries, query).map((one) => one.slug);

describe("articles", () => {
  it("have their own address and a place in the index", () => {
    expect(new Set(ARTICLES.map((one) => one.slug)).size).toBe(ARTICLES.length);
    const listed = [...sections("customers"), ...sections("shops")].flatMap(([, articles]) => articles);
    expect(listed).toHaveLength(ARTICLES.length);
  });

  it("link only to pages that exist", () => {
    const app = join(import.meta.dirname, "../../app");
    const groups = ["", "(buyer)", "(merchant)", "(docs)", "(account)", "(till)", "(ops)"];
    for (const href of ARTICLES.flatMap(linksIn)) {
      const url = new URL(href, "http://help.test");
      const topic = url.searchParams.get("topic");
      if (topic) expect(TOPICS.map((one) => one.value)).toContain(topic);
      const slug = url.pathname.match(/^\/help\/(?!contact)(.+)/)?.[1];
      if (slug) expect(ARTICLES.map((one) => one.slug)).toContain(slug);
      else expect(groups.some((group) => existsSync(join(app, group, url.pathname, "page.tsx"))), href).toBe(true);
    }
  });
});

describe("search", () => {
  it("understands how people put it", () => {
    expect(found("where is my refund")[0]).toBe("refunds");
    expect(found("I didn't get the login code")[0]).toBe("sign-in-code");
    expect(found("card declined")).toContain("payment-failed");
    expect(found("chargeback")).toEqual(expect.arrayContaining(["disputes", "problem-with-a-purchase"]));
    expect(found("sent to wrong person")[0]).toBe("send-money");
    expect(found("payout late")[0]).toBe("payouts");
    expect(found("cancel my membership")[0]).toBe("stop-a-subscription");
    expect(found("redeem my coffee pass")[0]).toBe("use-a-pass");
    expect(found("standing order")[0]).toBe("planned-payments");
    expect(found("quickbooks export")[0]).toBe("tax-and-books");
    expect(found("stop marketing emails")[0]).toBe("what-shops-see");
  });

  it("finds nothing rather than something unrelated", () => {
    expect(found("")).toEqual([]);
    expect(found("the and of")).toEqual([]);
    expect(found("zebra crossing")).toEqual([]);
  });
});
