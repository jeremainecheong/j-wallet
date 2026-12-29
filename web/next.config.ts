import type { NextConfig } from "next";

// What our pages may load and send. Stripe.js is the only outside code, and the only places a page can send anything are
// this server and Stripe. Scripts must stay 'unsafe-inline': pages are built ahead of time and Next.js, the theme and
// EarlyFetch put different inline scripts in each, while a nonce would mean building every page on every request. The
// buyer's and merchant's sessions are in cookies scripts cannot read, so they do not depend on this.
const dev = process.env.NODE_ENV === "development";
const stripeJs = "https://js.stripe.com https://*.js.stripe.com";
const contentSecurityPolicy = [
  "default-src 'self'",
  `script-src 'self' 'unsafe-inline' ${stripeJs}${dev ? " 'unsafe-eval'" : ""}`,
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob: https://*.stripe.com",
  "font-src 'self' data:",
  `connect-src 'self' https://api.stripe.com${dev ? " ws:" : ""}`,
  `frame-src 'self' ${stripeJs} https://hooks.stripe.com`,
  "worker-src 'self' blob:",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
].join("; ");

const securityHeaders = [
  { key: "Content-Security-Policy", value: contentSecurityPolicy },
  // Browsers act on this only over https.
  { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  // The camera reads codes to pay (components/app/Scanner), on our pages only.
  { key: "Permissions-Policy", value: "camera=(self), microphone=(), geolocation=(), payment=(self \"https://js.stripe.com\")" },
  // Popups stay allowed: a bank's card check may open one.
  { key: "Cross-Origin-Opener-Policy", value: "same-origin-allow-popups" },
];

const nextConfig: NextConfig = {
  poweredByHeader: false,
  cacheComponents: true,
  partialPrefetching: true,
  // The photographs are most of the home page's weight; AVIF is about half of WebP for them.
  images: { formats: ["image/avif", "image/webp"], qualities: [60, 75] },
  async headers() {
    // Art files keep their name, so they are cached for a month rather than forever.
    return [
      { source: "/:path*", headers: securityHeaders },
      { source: "/art/:path*", headers: [{ key: "Cache-Control", value: "public, max-age=2592000, stale-while-revalidate=86400" }] },
    ];
  },
  async redirects() {
    // Signed-out visitors go straight to sign-in, without a flash of the dashboard. Anyone with a cookie is checked by the page.
    const signedOut = { missing: [{ type: "cookie" as const, key: "jw_session" }], permanent: false };
    return [
      { source: "/dashboard", destination: "/sign-in", ...signedOut },
      { source: "/dashboard/:path+", destination: "/sign-in?next=/dashboard/:path*", ...signedOut },
      { source: "/till", destination: "/sign-in?next=/till", ...signedOut },
      { source: "/till/:path+", destination: "/sign-in?next=/till/:path*", ...signedOut },
    ];
  },
};

export default nextConfig;
