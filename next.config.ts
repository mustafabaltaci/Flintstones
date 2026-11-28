import type { NextConfig } from "next"

const nextConfig: NextConfig = {
  output: "standalone",
  agentRules: false,
  typescript: { tsconfigPath: "tsconfig.build.json" },
  async redirects() {
    return [
      { source: "/login", destination: "/sign-in", permanent: false },
      { source: "/register", destination: "/sign-up", permanent: false },
      { source: "/sign-in-:variant(2|3)", destination: "/sign-in", permanent: false },
      { source: "/sign-up-:variant(2|3)", destination: "/sign-up", permanent: false },
      { source: "/settings/:section(account|profile|appearance)", destination: "/settings", permanent: false },
    ]
  },
}

export default nextConfig
