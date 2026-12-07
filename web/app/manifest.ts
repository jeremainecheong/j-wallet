import type { MetadataRoute } from "next";

// Lets a phone add the wallet to its home screen and open it without browser chrome.
export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "jwallet",
    short_name: "jwallet",
    description: "Your sandbox wallet: balance, saved cards and one-tap checkout. No real money.",
    start_url: "/wallet",
    scope: "/",
    display: "standalone",
    background_color: "#111111",
    theme_color: "#111111",
    icons: [
      { src: "/icon.svg", sizes: "any", type: "image/svg+xml", purpose: "any" },
      { src: "/brand/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/brand/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      { src: "/brand/icon-maskable-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
    ],
  };
}
