import { NextResponse } from "next/server"
import { z } from "zod"

import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/form-answers"
import type { PlacementOptions, PlacementResult } from "@/lib/group-placement"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const members = z.array(z.uuid()).min(1)
const placementSchema = z.object({
  existing: z.array(z.object({ groupId: z.uuid(), memberIds: members })),
  newGroups: z.array(z.object({
    groupTypeId: z.uuid(),
    memberIds: members,
    name: z.string().trim().max(60),
    leaderId: z.uuid(),
  })),
})

export async function GET(_: Request, { params }: RouteContext<"/api/communities/[communityId]/placement">) {
  const { communityId } = await params
  if (!UUID.test(communityId)) return NextResponse.json({ error: "Community not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to prepare a placement." }, { status: 401 })

  const { data, error } = await db.rpc("get_community_placement_options", { p_community_id: communityId })
    .overrideTypes<PlacementOptions, { merge: false }>()
  if (error?.code === "42501") return NextResponse.json({ error: "Only community managers can prepare placements." }, { status: 403 })
  if (error || !data) return NextResponse.json({ error: "Could not prepare the placement. Try again." }, { status: 503 })

  return NextResponse.json(data, { headers: { "Cache-Control": "private, no-store" } })
}

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/placement">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId } = await params
  if (!UUID.test(communityId)) return NextResponse.json({ error: "Community not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to apply a placement." }, { status: 401 })

  const input = placementSchema.safeParse(await request.json().catch(() => null))
  if (!input.success) return NextResponse.json({ error: "Check the proposed groups and members." }, { status: 422 })

  const { data, error } = await db.rpc("apply_community_placement", {
    p_community_id: communityId,
    p_existing: input.data.existing,
    p_new: input.data.newGroups,
  }).overrideTypes<PlacementResult, { merge: false }>()
  if (error?.code === "42501") return NextResponse.json({ error: "Only community managers can apply placements." }, { status: 403 })
  if (error?.code === "23514" || error?.code === "55P03" || error?.code === "40P01") {
    return NextResponse.json({ error: "The placement is out of date or another change is in progress. Prepare a new proposal." }, { status: 409 })
  }
  if (error?.code === "22023") return NextResponse.json({ error: "Check the proposed group names, leaders and members." }, { status: 422 })
  if (error || !data) return NextResponse.json({ error: "Could not apply the placement. Prepare a new proposal before retrying." }, { status: 503 })

  return NextResponse.json(data)
}
