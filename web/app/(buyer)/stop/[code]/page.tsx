import type { Metadata } from "next";
import { Suspense } from "react";
import { BuyerShell } from "@/components/shell/BuyerShell";
import { StopMessages } from "./StopMessages";

// The address belongs to one customer and one shop, so it stays out of search results and other sites' logs.
export const metadata: Metadata = { title: "Stop messages", robots: { index: false }, referrer: "no-referrer" };

type Params = Promise<{ code: string }>;

async function Stop({ params }: { params: Params }) {
  return <StopMessages code={(await params).code} />;
}

export default function Page({ params }: { params: Params }) {
  return (
    <BuyerShell>
      <div className="mx-auto w-full max-w-md">
        <Suspense fallback={null}>
          <Stop params={params} />
        </Suspense>
      </div>
    </BuyerShell>
  );
}
