// The shop's page to go back to after paying, with the order's id added so the
// shop knows which one it is. core only stores web addresses; checking again
// here keeps anything else out of a link on our own page.
export function returnLink(returnUrl: string | null | undefined, orderId: string): string | null {
  if (!returnUrl) return null;
  let url: URL;
  try {
    url = new URL(returnUrl);
  } catch {
    return null;
  }
  if (url.protocol !== "https:" && url.protocol !== "http:") return null;
  url.searchParams.set("order_id", orderId);
  return url.toString();
}
