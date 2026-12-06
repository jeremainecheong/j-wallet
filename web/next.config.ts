import type { NextConfig } from "next";

// edge_api (Rails) serves GraphQL; the browser calls /graphql on this origin
// and Next.js forwards it, so there is no CORS to configure.
const edgeApiUrl = process.env.EDGE_API_URL ?? "http://localhost:3001";

const nextConfig: NextConfig = {
  cacheComponents: true,
  partialPrefetching: true,
  async rewrites() {
    return [{ source: "/graphql", destination: `${edgeApiUrl}/graphql` }];
  },
};

export default nextConfig;
