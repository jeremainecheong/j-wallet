import type { Metadata } from "next";
import { CustomerSearch } from "@/components/ops/CustomerSearch";
import { OpsHead } from "@/components/ops/parts";
import { Afresh } from "@/components/shell/Afresh";

export const metadata: Metadata = { title: "Customers" };

export default function CustomersPage() {
  return (
    <>
      <OpsHead title="Customers">Find a buyer or a shop from whatever they told you, and see everything that happened to them.</OpsHead>
      <Afresh>
        <CustomerSearch />
      </Afresh>
    </>
  );
}
