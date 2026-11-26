import type { NextConfig } from "next";

// BFF_URL and BASE_PATH are baked in at build time (rewrites + basePath are build-time in Next).
// Locally the browser calls /api/* on the dashboard origin and Next proxies it to the Rails BFF,
// which keeps the HttpOnly JWT cookie same-origin. In AWS the ALB routes /api straight to the BFF.
const nextConfig: NextConfig = {
  output: "standalone",
  basePath: process.env.BASE_PATH || undefined,
  async rewrites() {
    return [{ source: "/api/:path*", destination: `${process.env.BFF_URL || "http://bff:3000"}/api/:path*`, basePath: false }];
  },
};

export default nextConfig;
