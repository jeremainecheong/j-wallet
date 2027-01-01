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
].join("; ");
// Nobody may put our pages inside theirs, except the checkout made for it: it never uses a session, so there is nothing
// on it that a page around it could trick someone into doing (components/embed).
const EMBEDDED = "/embed/:path+";
const policy = (ancestors: string) => ({ key: "Content-Security-Policy", value: `${contentSecurityPolicy}; frame-ancestors ${ancestors}` });

const securityHeaders = [
  policy("'none'"),
  // Browsers act on this only over https.
  { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" },
  { key: "X-Content-Type-Options", value: "nosniff" },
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
  // Without a connection Next gives the page up for the browser's own error page, also when the page only looked for news by itself,
  // and what was typed is gone. With this it waits and asks again (components/app/Lost says so). A form is not sent again (lib/sentOnce).
  experimental: { useOffline: true },
  // The photographs are most of the home page's weight; AVIF is about half of WebP for them.
  images: { formats: ["image/avif", "image/webp"], qualities: [60, 75] },
  async headers() {
    // Art files keep their name, so they are cached for a month rather than forever.
    return [
      { source: "/:path*", headers: securityHeaders },
      { source: "/((?!embed/).*)", headers: [{ key: "X-Frame-Options", value: "DENY" }] },
      { source: EMBEDDED, headers: [policy("*")] },
      // Shops load this file on every page of theirs, so it is kept for an hour and then refreshed behind the scenes.
      {
        source: "/embed/v1.js",
        headers: [
          { key: "Cache-Control", value: "public, max-age=3600, stale-while-revalidate=604800" },
          { key: "Cross-Origin-Resource-Policy", value: "cross-origin" },
          { key: "Access-Control-Allow-Origin", value: "*" },
        ],
      },
      { source: "/:folder(art|film)/:path*", headers: [{ key: "Cache-Control", value: "public, max-age=2592000, stale-while-revalidate=86400" }] },
    ];
  },
  async redirects() {
    // Signed-out visitors go straight to sign-in, without a flash of the dashboard. Anyone with a cookie is checked by the page.
    const signedOut = { missing: [{ type: "cookie" as const, key: "jw_session" }], permanent: false };
    return [
      // Where the map was before it had the stories under it. The paths below /demo/map still answer it.
      { source: "/demo/map", destination: "/engineering", permanent: false },
      { source: "/dashboard", destination: "/sign-in", ...signedOut },
      { source: "/dashboard/:path+", destination: "/sign-in?next=/dashboard/:path*", ...signedOut },
      { source: "/till", destination: "/sign-in?next=/till", ...signedOut },
      { source: "/till/:path+", destination: "/sign-in?next=/till/:path*", ...signedOut },
    ];
  },
};

export default nextConfig;
