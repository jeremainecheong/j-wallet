"use client";

import { Coin } from "@/components/brand/Coin";
import { ArrowRight, Loader2 } from "@/components/icons";
import { DEMO_ROLES, PERSONAS } from "@/lib/demo/config";
import { Row } from "./Row";
import { useEnter } from "./useEnter";

// The three people to be.
export function People() {
  const { enter, entering } = useEnter();
  return DEMO_ROLES.map((role) => {
    const { name, title, pitch } = PERSONAS[role];
    return (
      <li key={role} className="border-b border-white/12">
        <button type="button" disabled={entering !== null} onClick={() => void enter(role)} className={Row.box}>
          <Coin name={name} className="size-13 text-xl" />
          <Row.Words title={`${name}, ${title}`} text={pitch} />
          {entering === role ? <Loader2 className="size-5 animate-spin" /> : <ArrowRight className={Row.arrow} />}
        </button>
      </li>
    );
  });
}
