import { NextResponse } from "next/server"
import { z } from "zod"

import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/database/workspace"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const decisionSchema = z.object({ decision: z.enum(["approved", "rejected"]) })

export async function POST(request: Request, { params }: RouteContext<"/api/groups/[groupId]/requests/[requestId]">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { groupId, requestId } = await params
  if (!UUID.test(groupId) || !UUID.test(requestId)) return NextResponse.json({ error: "Request not found." }, { status: 404 })

  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to review requests." }, { status: 401 })
  const input = decisionSchema.safeParse(await request.json().catch(() => null))
  if (!input.success) return NextResponse.json({ error: "Choose to approve or decline the request." }, { status: 422 })

  const { data: target, error: lookupError } = await db.from("community_group_join_requests")
    .select("id").eq("group_id", groupId).eq("id", requestId).maybeSingle()
  if (lookupError) return NextResponse.json({ error: "Could not load the request." }, { status: 503 })
  if (!target) return NextResponse.json({ error: "Request not found." }, { status: 404 })

  const { error } = await db.rpc("review_community_group_join_request", { p_request_id: requestId, p_decision: input.data.decision })
  if (error?.code === "42501") return NextResponse.json({ error: "Only the group leader and community managers can review requests." }, { status: 403 })
  if (error?.code === "23514") return NextResponse.json({ error: "The group is closed or at capacity." }, { status: 409 })
  if (error?.code === "23505") return NextResponse.json({ error: "This applicant already belongs to a group." }, { status: 409 })
  if (error) return NextResponse.json({ error: "Could not review the request. Refresh and check its status." }, { status: 409 })
  return NextResponse.json({})
}

