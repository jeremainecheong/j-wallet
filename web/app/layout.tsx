import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "J-Wallet",
  description: "Marketplace payments and wallet (Stripe sandbox, no real money)",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
