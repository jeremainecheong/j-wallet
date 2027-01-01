"use client";

import { createRoot } from "react-dom/client";
import { Coin } from "@/components/brand/Coin";
import { ShopMark } from "@/components/brand/ShopMark";
import { calm } from "@/lib/motion/calm";
import { shopLook, shopTrim } from "@/lib/shopLook";
import { EnvelopeBack, EnvelopeFlap, EnvelopeFront } from "./Envelope";

// What the slip says, and whose seal is on the envelope: a shop's, or that of the person it goes to.
type Letter = { slip: string } & ({ shop: string } | { to: string });

// Money, a bill or a message on its way: the slip goes into an envelope, the envelope is sealed and flies off. It stands outside
// the page, so it goes on when a dialog closes or the next page opens. Only a picture: whoever calls this also says in words that
// something was sent. Nothing with reduced motion.
export function post(letter: Letter) {
  if (calm()) return;
  const box = document.createElement("div");
  document.body.append(box);
  const root = createRoot(box);
  root.render(
    <Posted
      letter={letter}
      onGone={() => {
        root.unmount();
        box.remove();
      }}
    />,
  );
}

const Posted = ({ letter, onGone }: { letter: Letter; onGone: () => void }) => (
  <div className="posted" aria-hidden>
    <div className="posted-envelope" onAnimationEnd={(event) => event.animationName === "posted-off" && onGone()}>
      <div className="envelope-paper absolute inset-0">
        <EnvelopeBack />
      </div>
      <div className="posted-slip rounded-md bg-[#fdfdfc] px-4 pt-5 text-center text-neutral-900 shadow-[0_0_0_1px_#161a1714]">
        <p className="truncate font-figure text-[2rem] leading-none">{letter.slip}</p>
      </div>
      <div className="posted-front">
        <EnvelopeFront />
      </div>
      <div className="posted-top">
        <EnvelopeFlap
          lining={"shop" in letter ? shopTrim(shopLook(letter.shop)) : "#8f9d86"}
          seal={"shop" in letter ? <ShopMark name={letter.shop} className="size-13 text-2xl" /> : <Coin name={letter.to} className="size-13 text-xl" />}
          className="posted-flap"
        />
      </div>
    </div>
  </div>
);
