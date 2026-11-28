import { NextResponse, type NextRequest } from "next/server"
import { getAuth } from "@/lib/auth"
import { isSameOriginRequest } from "@/lib/same-origin-request"

export async function POST(request: NextRequest) {
  if (!isSameOriginRequest(request)) {
    return NextResponse.json({ error: "This request could not be verified." }, { status: 403 })
  }

  // Route this through Better Auth so its IP rate limit and session middleware apply.
  const url = new URL("/api/auth/delete-account", request.url)
  return getAuth().handler(new Request(url, request))
}
