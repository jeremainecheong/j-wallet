import { Button } from "@/components/ui/button";
import { Scan } from "@/components/icons";
import { StampCard } from "@/components/rewards/StampCard";

// A wallet that has never paid a shop: what a first visit does, and the way to make it.
export function FirstVisit({ onScan }: { onScan: () => void }) {
  return (
    <section aria-labelledby="first-visit" className="surface space-y-5 p-5" data-testid="first-visit">
      <div>
        <h2 id="first-visit" className="font-display text-xl leading-tight text-balance">
          Your first stamp is one coffee away
        </h2>
        <p className="text-muted-foreground mt-2 text-sm text-pretty">
          Add test funds, then scan the code at a shop with rewards. Pay from your balance and its stamp lands here. Fill the card and the next one is free.
        </p>
      </div>
      <StampCard name={null} every={10} stamps={0} next />
      <Button size="lg" className="w-full" onClick={onScan}>
        <Scan /> Scan to pay
      </Button>
    </section>
  );
}
