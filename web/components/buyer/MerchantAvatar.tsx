import { Coin } from "@/components/brand/Coin";

// A shop is its coin: same name, same engraving, on every screen.
export function MerchantAvatar({ name, className }: { name: string | null | undefined; className?: string }) {
  return <Coin name={name} className={className} />;
}
