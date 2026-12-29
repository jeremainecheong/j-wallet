import { expect, it } from "vitest";
import { frameHtml } from "./frameHtml";

const html = "<html><head><style>@media (prefers-color-scheme: dark) { a {} }</style></head></html>";

it("opens links in a new tab and follows the app's theme", () => {
  expect(frameHtml(html, true)).toBe('<html><head><base target="_blank"><style>@media all { a {} }</style></head></html>');
  expect(frameHtml(html, false)).toContain("@media not all {");
});
