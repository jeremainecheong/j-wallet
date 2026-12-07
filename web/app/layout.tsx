import type { Metadata, Viewport } from "next";
import { GeistMono } from "geist/font/mono";
import { GeistSans } from "geist/font/sans";
import { Instrument_Serif } from "next/font/google";
import { ThemeProvider } from "@/components/shell/ThemeProvider";
import { Toaster } from "@/components/ui/sonner";
import "./globals.css";

// The display serif for hero headlines and page titles; Geist does everything else.
const display = Instrument_Serif({ weight: "400", style: ["normal", "italic"], subsets: ["latin"], variable: "--font-instrument-serif" });

export const metadata: Metadata = {
  title: { template: "%s · jwallet", default: "jwallet" },
  description: "Marketplace payments and wallet (Stripe sandbox, no real money)",
  appleWebApp: { capable: true, title: "jwallet", statusBarStyle: "default" },
};

export const viewport: Viewport = {
  viewportFit: "cover",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#f8f5ec" },
    { media: "(prefers-color-scheme: dark)", color: "#08140f" },
  ],
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en" suppressHydrationWarning className={`${GeistSans.variable} ${GeistMono.variable} ${display.variable}`}>
      <body className="min-h-dvh font-sans">
        <ThemeProvider attribute="class" defaultTheme="system" enableSystem disableTransitionOnChange>
          {children}
          <Toaster richColors closeButton mobileOffset={{ bottom: "calc(5rem + env(safe-area-inset-bottom))" }} />
        </ThemeProvider>
      </body>
    </html>
  );
}
