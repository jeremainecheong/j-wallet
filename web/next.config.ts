import type { NextConfig } from "next";

// edge_api (Rails) serves GraphQL; the browser calls /graphql on this origin
// and Next.js forwards it, so there is no CORS to configure.
const edgeApiUrl = process.env.EDGE_API_URL ?? "http://localhost:3001";

const nextConfig: NextConfig = {
  cacheComponents: true,
  partialPrefetching: true,
  // The photographs are most of the home page's weight; AVIF is about half of WebP for them.
  images: { formats: ["image/avif", "image/webp"], qualities: [60, 75] },
  async headers() {
    // Art files keep their name, so they are cached for a month rather than forever.
    return [{ source: "/art/:path*", headers: [{ key: "Cache-Control", value: "public, max-age=2592000, stale-while-revalidate=86400" }] }];
  },
  async redirects() {
    // Signed-out visitors go straight to sign-in, without a flash of the dashboard. Anyone with a cookie is checked by the page.
    const signedOut = { missing: [{ type: "cookie" as const, key: "jw_session" }], permanent: false };
    return [
      { source: "/dashboard", destination: "/sign-in", ...signedOut },
      { source: "/dashboard/:path+", destination: "/sign-in?next=/dashboard/:path*", ...signedOut },
    ];
  },
  async rewrites() {
    return [{ source: "/graphql", destination: `${edgeApiUrl}/graphql` }];
  },
};

export default nextConfig;
