import { NextResponse } from "next/server"

import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/groups/[groupId]/delete">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId, groupId } = await params
  if (!UUID.test(communityId) || !UUID.test(groupId)) return NextResponse.json({ error: "Group not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to delete a group." }, { status: 401 })

  const { error } = await db.rpc("delete_community_group", { p_community_id: communityId, p_group_id: groupId })
  if (error?.code === "42501") return NextResponse.json({ error: "Only the community owner or a manager can delete this group." }, { status: 403 })
  if (error?.code === "P0002") return NextResponse.json({ error: "Group not found." }, { status: 404 })
  if (error?.code === "55P03" || error?.code === "40P01") {
    return NextResponse.json({ error: "The group is changing. Refresh and try again." }, { status: 409 })
  }
  if (error) {
    console.error("Group deletion failed", { code: error.code })
    return NextResponse.json({ error: "Could not delete the group. Try again." }, { status: 503 })
  }
  return NextResponse.json({ href: `/communities/${communityId}` })
}
