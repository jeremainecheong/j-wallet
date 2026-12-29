import type { Metadata, Viewport } from "next";
import { Suspense } from "react";
import { Geist, Geist_Mono, Instrument_Serif } from "next/font/google";
import { DemoDock } from "@/components/demo/DemoDock";
import { ThemeProvider } from "@/components/shell/ThemeProvider";
import { Toaster } from "@/components/ui/sonner";
import { demoEnabled } from "@/lib/demo/config";
import "./globals.css";

// The display serif for hero headlines and page titles; Geist does everything else. Only the two faces every page opens
// with are preloaded: the italic and the mono arrive when a page first uses them. Each face is split by alphabet, and a
// browser fetches only the parts whose letters are on the page.
const sans = Geist({ subsets: ["latin"], variable: "--font-geist-sans" });
const display = Instrument_Serif({ weight: "400", style: "normal", subsets: ["latin"], variable: "--font-instrument-serif" });
const displayItalic = Instrument_Serif({
  weight: "400",
  style: "italic",
  subsets: ["latin"],
  variable: "--font-instrument-serif-italic",
  preload: false,
});
const mono = Geist_Mono({ subsets: ["latin"], variable: "--font-geist-mono", preload: false });

export const metadata: Metadata = {
  // Where the sharing image is served from; set WEB_BASE_URL when building for a public address.
  metadataBase: new URL(process.env.WEB_BASE_URL ?? "http://localhost:3000"),
  title: { template: "%s · jwallet", default: "jwallet" },
  description: "One wallet for your balance and your cards. Pay in one tap, send money in seconds, see every cent.",
  appleWebApp: { capable: true, title: "jwallet", statusBarStyle: "default" },
};

export const viewport: Viewport = {
  viewportFit: "cover",
  // The keyboard shrinks the page, so sheets pinned to the bottom stay above it.
  interactiveWidget: "resizes-content",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#fafafa" },
    { media: "(prefers-color-scheme: dark)", color: "#0a0a0a" },
  ],
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en" suppressHydrationWarning className={`${sans.variable} ${mono.variable} ${display.variable} ${displayItalic.variable}`}>
      <body className="min-h-dvh font-sans">
        <ThemeProvider attribute="class" defaultTheme="system" enableSystem disableTransitionOnChange>
          {children}
          {demoEnabled && (
            <Suspense>
              <DemoDock />
            </Suspense>
          )}
          <Toaster richColors closeButton mobileOffset={{ bottom: "calc(5rem + env(safe-area-inset-bottom))" }} />
        </ThemeProvider>
      </body>
    </html>
  );
}
