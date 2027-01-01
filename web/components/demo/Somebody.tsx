import { Coin } from "@/components/brand/Coin";
import { ShopMark } from "@/components/brand/ShopMark";
import { PERSONAS } from "@/lib/demo/config";

// Whoever a line of the demo is about: a shop by its mark, a person by their first letter.
export function Somebody({ name, shop = name === PERSONAS.merchant.name, className }: { name: string | null | undefined; shop?: boolean; className?: string }) {
  return shop ? <ShopMark name={name} className={className} /> : <Coin name={name} className={className} />;
}
