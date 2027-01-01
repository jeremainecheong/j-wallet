import { Coin } from "@/components/brand/Coin";
import { Landmark, Layers, Lock, Mail, Send, Store, Webhook } from "@/components/icons";
import type { PlaceId } from "@/lib/demo/map";
import { cn } from "@/lib/utils";
import * as logos from "./logos";

const logo = (d: string) => {
  const Logo = ({ className }: { className?: string }) => (
    <svg viewBox="0 0 24 24" fill="currentColor" aria-hidden className={className}>
      <path d={d} />
    </svg>
  );
  return Logo;
};

// What we made ourselves has one of our own drawings, and what others made has their logo.
const FACES: Record<Exclude<PlaceId, "you">, React.ComponentType<{ className?: string }>> = {
  web: logo(logos.Next),
  api: logo(logos.Rails),
  redis: logo(logos.Redis),
  core: logo(logos.Ruby),
  database: logo(logos.Cockroach),
  temporal: logo(logos.Temporal),
  orchestrator: Layers,
  bridge: Landmark,
  stripe: logo(logos.Stripe),
  kafka: logo(logos.Kafka),
  webhooks: Webhook,
  shop: Store,
  mail: Send,
  inbox: Mail,
  seal: Lock,
  recon: logo(logos.Python),
  flink: logo(logos.Flink),
};

export function Face({ id, className }: { id: PlaceId; className?: string }) {
  if (id === "you") return <Coin name="Ines Calder" finish="silver" className={cn("size-full text-[45cqw]", className)} />;
  const Drawing = FACES[id];
  return <Drawing className={cn("size-[46%]", className)} />;
}
