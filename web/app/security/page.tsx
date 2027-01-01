import type { Metadata } from "next";
import { LegalPage } from "@/components/legal/LegalPage";
import { SECURITY } from "@/lib/legal/documents";

export const metadata: Metadata = { title: SECURITY.title, description: SECURITY.summary };

const FACTS = ["There are no passwords to steal. You sign in with a code, or with your face.", "A payment you repeat by accident is made once.", "Card numbers go straight to Stripe. We never see them."];

export default function Page() {
  return <LegalPage document={SECURITY} picture={{ src: "/art/photos/security.webp", near: "max-md:object-[88%_50%]" }} facts={FACTS} />;
}
