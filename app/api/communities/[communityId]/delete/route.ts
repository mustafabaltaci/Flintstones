import { NextResponse } from "next/server"

import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/delete">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId } = await params
  if (!UUID.test(communityId)) return NextResponse.json({ error: "Community not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to delete a community." }, { status: 401 })

  const input = await request.json().catch(() => null)
  if (input?.confirmation !== "DELETE") {
    return NextResponse.json({ error: "Type DELETE to confirm." }, { status: 422 })
  }
  const { error } = await db.rpc("delete_owned_community", { p_community_id: communityId })
  if (error?.code === "42501") return NextResponse.json({ error: "Only the community owner can delete this community." }, { status: 403 })
  if (error?.code === "P0002") return NextResponse.json({ error: "Community not found." }, { status: 404 })
  if (error?.code === "55P03" || error?.code === "40P01") {
    return NextResponse.json({ error: "The community is changing. Refresh and try again." }, { status: 409 })
  }
  if (error) {
    console.error("Community deletion failed", { code: error.code })
    return NextResponse.json({ error: "Could not delete the community. Try again." }, { status: 503 })
  }
  return NextResponse.json({ href: "/communities" })
}
