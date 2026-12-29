// W3C trace context for calls the browser makes. Every /graphql request starts
// its own trace, so a payment can be followed from the tap to the ledger. The
// ids are random and say nothing about the buyer.
const hex = (bytes: number) =>
  Array.from(crypto.getRandomValues(new Uint8Array(bytes)), (byte) => byte.toString(16).padStart(2, "0")).join("");

export const newTraceparent = () => `00-${hex(16)}-${hex(8)}-01`;
