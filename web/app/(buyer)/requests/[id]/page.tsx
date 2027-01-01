import type { Metadata } from "next";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { EarlyFetch } from "@/components/shell/EarlyFetch";
import { Soon } from "@/components/shell/Soon";
import { REQUEST_QUERY } from "@/graphql/requests";
import { ORDER_ID } from "@/lib/earlyFetch";
import { RequestPage } from "./RequestPage";

// Whoever has the link may see the request, so it stays out of search results and other sites' logs.
export const metadata: Metadata = { title: "Money request", robots: { index: false }, referrer: "no-referrer" };

async function Request({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  return <RequestPage id={id} />;
}

export default function Page({ params }: { params: Promise<{ id: string }> }) {
  return (
    <BuyerShell>
      <EarlyFetch requests={[{ query: REQUEST_QUERY, variables: { id: ORDER_ID } }]} />
      <div className="mx-auto w-full max-w-[35rem] md:pt-6">
        <Soon fallback={null}>
          <Request params={params} />
        </Soon>
      </div>
    </BuyerShell>
  );
}
