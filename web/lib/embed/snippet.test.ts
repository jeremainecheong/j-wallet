import { expect, test } from "vitest";
import { PLAIN, snippet } from "./snippet";

const HOME = "https://jwallet.example";

test("a plain button is as short as it gets, and still sells where scripts are off", () => {
  expect(snippet(HOME, "abc", { ...PLAIN, label: "Buy for $24.00" })).toBe(
    `<script async src="https://jwallet.example/embed/v1.js"></script>
<jwallet-button link="abc">
  <a href="https://jwallet.example/pay/abc">Buy for $24.00</a>
</jwallet-button>`,
  );
});

test("choices become attributes, and what was typed cannot become markup", () => {
  const code = snippet(HOME, "abc", { look: "light", shape: "square", layout: "card", label: `<img src=x> "Tea" & cake`, successUrl: `https://shop.example/?a=1&b="2"` });
  expect(code).toContain(`look="light" shape="square" layout="card" success-url="https://shop.example/?a=1&amp;b=&quot;2&quot;"`);
  expect(code).toContain(`>&lt;img src=x&gt; &quot;Tea&quot; &amp; cake</a>`);
});

test("a button without words still says something", () => {
  expect(snippet(HOME, "abc", PLAIN)).toContain(">Buy now</a>");
});
