import { StampCard } from "@/components/rewards/StampCard";

// A wallet that has never paid a shop: what a first visit does. The way to make it is the button on the wallet.
export function FirstVisit() {
  return (
    <section aria-labelledby="first-visit" className="surface space-y-5 p-5" data-testid="first-visit">
      <div>
        <h2 id="first-visit" className="font-display text-xl leading-[1.02] text-balance">
          Your first stamp is one visit away
        </h2>
        <p className="text-muted-foreground mt-2 text-sm text-pretty">
          Scan the code at a shop with rewards and pay by card or from your balance. Its stamp lands here. Fill the card and the next one is free.
        </p>
      </div>
      <StampCard name={null} every={10} stamps={0} next />
    </section>
  );
}
