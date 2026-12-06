import type { MetadataRoute } from "next";

// Lets a phone add the wallet to its home screen and open it without browser chrome.
export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "J-Wallet",
    short_name: "J-Wallet",
    description: "Your sandbox wallet: balance, saved cards and one-tap checkout. No real money.",
    start_url: "/wallet",
    scope: "/",
    display: "standalone",
    background_color: "#f6f7f9",
    theme_color: "#f6f7f9",
    icons: [{ src: "/icon.svg", sizes: "any", type: "image/svg+xml", purpose: "any" }],
  };
}
