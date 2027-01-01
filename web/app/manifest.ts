import type { MetadataRoute } from "next";

// Lets a phone add the wallet to its home screen and open it without browser chrome. Shops have their own at
// /shop.webmanifest.
export default function manifest(): MetadataRoute.Manifest {
  return {
    id: "/wallet",
    name: "jwallet",
    short_name: "jwallet",
    description: "Pay at your favourite shops and collect their stamps as you go. A demo: no real money.",
    start_url: "/wallet",
    // The whole site, so signing in and paying a shop stay inside the app.
    scope: "/",
    display: "standalone",
    background_color: "#455d49",
    theme_color: "#455d49",
    categories: ["finance", "shopping"],
    icons: [
      { src: "/brand/icon-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/brand/icon-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      { src: "/brand/icon-maskable-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
    ],
    shortcuts: [
      { name: "Scan to pay", url: "/wallet?open=scan" },
      { name: "Send money", url: "/wallet?open=send" },
      { name: "Request money", url: "/wallet?open=request" },
    ],
    screenshots: [
      { src: "/brand/screen-home.webp", sizes: "780x1688", type: "image/webp", form_factor: "narrow", label: "Your balance and everything you do with it" },
      { src: "/brand/screen-scanner.webp", sizes: "780x1688", type: "image/webp", form_factor: "narrow", label: "Point the camera at a shop's code to pay" },
    ],
  };
}
