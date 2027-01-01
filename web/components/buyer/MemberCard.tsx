"use client";

import { Coin } from "@/components/brand/Coin";
import { Check } from "@/components/icons";
import { useBuyerIdentity } from "@/components/identity/useBuyerIdentity";
import { Lockup } from "@/components/shell/Logo";

// Whose wallet this is, as the card with your picture on it that everybody carries in theirs.
export function MemberCard({ buyerId, email }: { buyerId: string; email: string | null }) {
  const { state } = useBuyerIdentity();
  const verified = state.kind === "ready" && state.identity.nextAction === "NONE";
  return (
    <div className="@container max-w-[23rem]">
      <div
        data-tilt
        className="big-text:aspect-auto big-text:gap-8 relative isolate flex aspect-[1.586] flex-col justify-between overflow-clip rounded-[1.35rem] bg-[linear-gradient(140deg,#e9efe6,#c9d5c3_62%,#b9c8b1)] p-[6cqw] text-[#161a17] shadow-[inset_0_0_0_1px_#ffffff80,0_18px_28px_-18px_#161a1766]"
      >
        <div className="flex items-start justify-between gap-3">
          <Lockup className="text-[max(1rem,5cqw)] text-[#455d49]" />
          {verified && (
            <span aria-hidden className="grid size-[11cqw] place-items-center rounded-full bg-[#455d49] text-white">
              <Check className="size-[6cqw]" />
            </span>
          )}
        </div>
        <div className="flex items-end gap-[4.5cqw]">
          <Coin name={email ?? "Guest"} className="size-[24cqw] rounded-[18%] text-[12cqw] shadow-[0_0_0_1cqw_#ffffffb3]" />
          <div className="min-w-0 flex-1">
            <p className="line-clamp-2 text-[max(1rem,4.6cqw)] leading-tight font-semibold tracking-tight break-words" data-testid="viewer-email">
              {email ?? "Sandbox guest"}
            </p>
            <p className="tabular mt-[1.5cqw] font-mono text-[max(0.8rem,3.6cqw)] text-[#3d463f]" aria-hidden>
              {buyerId.slice(0, 4)} {buyerId.slice(4, 8)}
            </p>
          </div>
        </div>
      </div>
      <p className="text-muted-foreground mt-4">{email ? "Signs in with a one-time code" : "Sign in with your email to keep this wallet"}</p>
    </div>
  );
}
