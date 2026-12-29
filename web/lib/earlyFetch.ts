import { SIGNED_IN_KEY } from "./buyerSession";

// A head start on a page's first reads. The buyer pages are static HTML, so without this the balance request waits for
// the whole bundle to download and run. EarlyFetch puts a few lines of script in the HTML that send the same requests
// at once; graphql() then picks up the answer already on its way instead of asking again.

type Early = { mark: string; answers: Record<string, Promise<Response> | undefined> };
declare global {
  interface Window {
    __jwEarly?: Early;
  }
}

export type EarlyRequest = { query: string; variables?: Record<string, unknown> };

export const requestBody = ({ query, variables }: EarlyRequest) => JSON.stringify({ query, variables: variables ?? {} });

// ORDER_ID stands for the id in /checkout/<id>, /requests/<id> or /subscriptions/<id>, which the static HTML cannot know.
export const ORDER_ID = "__ORDER_ID__";

export function earlyScript(requests: EarlyRequest[]): string {
  // "<" is escaped so no query text can close the script element.
  const bodies = JSON.stringify(requests.map(requestBody)).replace(/</g, "\\u003c");
  return `(function(){try{var t=localStorage.getItem("${SIGNED_IN_KEY}");if(!t)return;var m=/^\\/(?:checkout|requests|subscriptions)\\/([0-9a-fA-F-]{36})$/.exec(location.pathname),a={};${bodies}.forEach(function(b){if(b.indexOf("${ORDER_ID}")>=0){if(!m)return;b=b.replace("${ORDER_ID}",m[1])}a[b]=fetch("/graphql",{method:"POST",headers:{"Content-Type":"application/json",Accept:"application/graphql-response+json, application/json"},body:b});a[b].catch(function(){})});window.__jwEarly={mark:t,answers:a}}catch(e){}})()`;
}

// The early answer for this exact request, once. A different mark (signed in or out since) never matches.
export function takeEarly(body: string, mark: string | null): Promise<Response> | null {
  if (typeof window === "undefined") return null;
  const early = window.__jwEarly;
  const answer = early?.answers[body];
  if (!early || !answer || early.mark !== mark) return null;
  delete early.answers[body];
  return answer;
}
