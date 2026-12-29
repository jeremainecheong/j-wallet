"use client";

import { Button } from "@/components/ui/button";

export const PrintButton = () => (
  <Button variant="outline" className="print:hidden" onClick={() => window.print()}>
    Print
  </Button>
);
