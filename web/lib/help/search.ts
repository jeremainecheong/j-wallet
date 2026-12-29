// Finding an article by whatever someone types. All in the browser, so nothing they type is sent anywhere.
import { type Article, textOf } from "./articles";

export type Entry = Pick<Article, "slug" | "title" | "summary" | "audience"> & { words: string };

export const entry = (one: Article): Entry => ({
  slug: one.slug,
  title: one.title,
  summary: one.summary,
  audience: one.audience,
  words: `${one.section} ${one.also ?? ""} ${textOf(one)}`.toLowerCase(),
});

const SMALL = new Set("a an and are be by can do does for from get how i in is it me my not of on or the there this to was what when where why with you your".split(" "));

// "refunded" finds refund, "payments" finds payment.
const stem = (word: string) => (word.length > 4 ? word.replace(/(ing|ed|es|s)$/, "") : word);

/** Best first. A word in the title counts most; articles missing most of the words are left out. */
export function searchHelp(entries: Entry[], query: string, limit = 6): Entry[] {
  const typed = query.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? [];
  const words = [...new Set(typed.filter((word) => !SMALL.has(word)).map(stem))];
  if (words.length === 0) return [];
  return entries
    .map((one) => {
      const title = one.title.toLowerCase();
      const summary = one.summary.toLowerCase();
      const scores = words.map((word) => (title.includes(word) ? 6 : summary.includes(word) ? 3 : one.words.includes(word) ? 1 : 0));
      return { one, found: scores.filter(Boolean).length, score: scores.reduce((sum: number, score) => sum + score, 0) };
    })
    .filter(({ found }) => found >= Math.ceil(words.length / 2))
    .sort((a, b) => b.found - a.found || b.score - a.score)
    .slice(0, limit)
    .map(({ one }) => one);
}
