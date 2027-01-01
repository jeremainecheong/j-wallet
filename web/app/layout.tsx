import type { Metadata, Viewport } from "next";
import { Suspense } from "react";
import { Geist_Mono, Hanken_Grotesk } from "next/font/google";
import localFont from "next/font/local";
import { DemoDock } from "@/components/demo/DemoDock";
import { Pointer } from "@/components/motion/Pointer";
import { ThemeProvider } from "@/components/shell/ThemeProvider";
import { SkipLink } from "@/components/shell/SkipLink";
import { Toaster } from "@/components/ui/sonner";
import { demoEnabled } from "@/lib/demo/config";
import "./globals.css";

// A broad face for headlines and large amounts (our own cut of it, design/type), one family for everything else, and a mono
// for ids. The mono is not preloaded: it arrives when a page first uses it. The families from Google are split by alphabet,
// and a browser fetches only the parts whose letters are on the page.
const display = localFont({
  src: "./fonts/jwallet-display.woff2",
  weight: "600 800",
  declarations: [{ prop: "font-stretch", value: "100% 125%" }],
  variable: "--font-jwallet-display",
});
const sans = Hanken_Grotesk({ subsets: ["latin"], variable: "--font-hanken-grotesk" });
const mono = Geist_Mono({ subsets: ["latin"], variable: "--font-geist-mono", preload: false });

export const metadata: Metadata = {
  // Where the sharing image is served from; set WEB_BASE_URL when building for a public address.
  metadataBase: new URL(process.env.WEB_BASE_URL ?? "http://localhost:3000"),
  title: { template: "%s · jwallet", default: "jwallet" },
  description: "Pay at the shops you love and collect their stamps as you go. One wallet for every shop's rewards.",
  appleWebApp: { capable: true, title: "jwallet", statusBarStyle: "default" },
};

export const viewport: Viewport = {
  viewportFit: "cover",
  // The keyboard shrinks the page, so sheets pinned to the bottom stay above it.
  interactiveWidget: "resizes-content",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#ffffff" },
    { media: "(prefers-color-scheme: dark)", color: "#0f1210" },
  ],
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en" suppressHydrationWarning className={`${display.variable} ${sans.variable} ${mono.variable}`}>
      <body className="min-h-dvh font-sans">
        <ThemeProvider attribute="class" defaultTheme="system" enableSystem disableTransitionOnChange>
          <SkipLink />
          {demoEnabled && (
            <Suspense>
              <DemoDock />
            </Suspense>
          )}
          {children}
          <Pointer />
          {/* At the top: on a phone the bottom edge holds the tab bar, the Pay button and every sheet's own message. */}
          <Toaster className="print:hidden" richColors closeButton position="top-center" mobileOffset={{ top: "calc(4.5rem + env(safe-area-inset-top))" }} />
        </ThemeProvider>
      </body>
    </html>
  );
}
