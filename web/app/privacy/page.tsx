import type { Metadata } from "next";
import { LegalPage } from "@/components/legal/LegalPage";
import { PRIVACY } from "@/lib/legal/documents";

export const metadata: Metadata = { title: PRIVACY.title, description: PRIVACY.summary };

export default function Page() {
  return <LegalPage document={PRIVACY} />;
}
