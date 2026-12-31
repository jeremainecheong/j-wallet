// Does this version of the website work? Opens public pages, and every script and style file they
// name, again and again for a while. Exits 1 at the first thing that is wrong.
//   node web-check.mjs http://web-preview:3000 20
const [url, seconds] = [process.argv[2], Number(process.argv[3])];
// /status and /help are made from edge-api's answers, so they also show that web can reach it.
const PAGES = ["/", "/pricing", "/sign-in", "/docs", "/help", "/status"];

async function open(path) {
  const response = await fetch(new URL(path, url), { redirect: "follow", signal: AbortSignal.timeout(15_000) });
  const body = await response.text();
  if (!response.ok) throw new Error(`${path} answered ${response.status}`);
  if (!body) throw new Error(`${path} is empty`);
  return body;
}

const seen = new Set();
const until = Date.now() + seconds * 1000;
let rounds = 0;
try {
  do {
    for (const page of PAGES) {
      const html = await open(page);
      if (!html.includes("</html>")) throw new Error(`${page} was cut off`);
      const files = new Set([...html.matchAll(/(?:src|href)="(\/_next\/static\/[^"]+)"/g)].map((m) => m[1].replaceAll("&amp;", "&")));
      if (files.size === 0) throw new Error(`${page} names no scripts or styles`);
      for (const file of files) if (!seen.has(file)) await open(file), seen.add(file);
    }
    rounds += 1;
    await new Promise((done) => setTimeout(done, 1000));
  } while (Date.now() < until);
  console.log(JSON.stringify({ event: "web_check.passed", url, rounds, pages: PAGES.length, files: seen.size }));
} catch (error) {
  console.log(JSON.stringify({ event: "web_check.failed", url, rounds, message: `${error.message}${error.cause ? ` (${error.cause.message})` : ""}` }));
  process.exit(1);
}
