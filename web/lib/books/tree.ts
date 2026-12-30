import { hashLeaf, hashPair, toBase64 } from "./proof";

// The rows of the tree over some texts, the leaves first and the root last. A hash without a partner moves up as it is,
// which gives the same root as RFC 9162's definition.
export async function treeRows(texts: string[]): Promise<string[][]> {
  let row: Uint8Array[] = await Promise.all(texts.map((text) => hashLeaf(new TextEncoder().encode(text))));
  const rows = [row];
  while (row.length > 1) {
    const above: Uint8Array[] = [];
    for (let i = 0; i < row.length; i += 2) above.push(row[i + 1] ? await hashPair(row[i], row[i + 1]) : row[i]);
    row = above;
    rows.push(row);
  }
  return rows.map((one) => one.map(toBase64));
}
