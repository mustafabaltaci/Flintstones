import { getAuth } from "@/lib/auth"

const accountEndpoints = new Set(["sign-up/email", "sign-in/email", "sign-out"])

export async function POST(request: Request, { params }: RouteContext<"/api/auth/[...all]">) {
  const { all } = await params
  if (!accountEndpoints.has(all.join("/"))) return new Response(null, { status: 404 })
  return getAuth().handler(request)
}
