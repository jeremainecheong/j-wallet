import { A, DocTitle } from "@/components/docs/prose";

export default function DocsNotFound() {
  return (
    <DocTitle title="No such page">
      Start from the <A href="/docs">overview</A>, or search from the top of the page.
    </DocTitle>
  );
}
