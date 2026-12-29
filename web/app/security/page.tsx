import type { Metadata } from "next";
import { LegalPage } from "@/components/legal/LegalPage";
import { SECURITY } from "@/lib/legal/documents";

export const metadata: Metadata = { title: SECURITY.title, description: SECURITY.summary };

export default function Page() {
  return <LegalPage document={SECURITY} />;
}
