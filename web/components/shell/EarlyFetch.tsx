import { earlyScript, type EarlyRequest } from "@/lib/earlyFetch";

export function EarlyFetch({ requests }: { requests: EarlyRequest[] }) {
  return <script dangerouslySetInnerHTML={{ __html: earlyScript(requests) }} />;
}
