import { NextResponse } from "next/server"
import { z } from "zod"

import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const membershipAction = z.discriminatedUnion("action", [
  z.object({ action: z.literal("leave_group"), groupId: z.uuid() }),
  z.object({ action: z.enum(["leave_community", "remove_member"]) }),
])

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/members/[memberId]/membership">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId, memberId } = await params
  if (!UUID.test(communityId) || !UUID.test(memberId)) return NextResponse.json({ error: "Membership not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to change a membership." }, { status: 401 })

  const input = membershipAction.safeParse(await request.json().catch(() => null))
  if (!input.success) return NextResponse.json({ error: "Choose a valid membership action." }, { status: 422 })

  const { action } = input.data
  const { error } = await db.rpc("end_community_membership", {
    p_community_id: communityId,
    p_member_id: memberId,
    p_action: action,
    p_group_id: input.data.action === "leave_group" ? input.data.groupId : null,
  })
  if (error?.code === "42501") return NextResponse.json({ error: "You do not have permission to change this membership." }, { status: 403 })
  if (error?.code === "P0002") return NextResponse.json({ error: "Membership not found." }, { status: 404 })
  if (error?.code === "23514" || error?.code === "55P03" || error?.code === "40P01") {
    return NextResponse.json({ error: "This membership is changing. Refresh the page before trying again." }, { status: 409 })
  }
  if (error) return NextResponse.json({ error: "Could not change the membership. Try again." }, { status: 503 })

  const community = `/communities/${communityId}`
  const href = action === "leave_group" ? community : action === "remove_member" ? `${community}/members` : "/communities"
  return NextResponse.json({ href })
}
