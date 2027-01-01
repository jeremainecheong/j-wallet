import { ShopMark } from "@/components/brand/ShopMark";

// A shop is its mark: the same on its card, in the list of payments and on a receipt.
export function MerchantAvatar({ name, className }: { name: string | null | undefined; className?: string }) {
  return <ShopMark name={name} className={className} />;
}
