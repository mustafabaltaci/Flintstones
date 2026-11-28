import { NextResponse } from "next/server"
import { z } from "zod"

import { accessPolicies } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/database/workspace"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const actionSchema = z.discriminatedUnion("action", [
  z.object({ action: z.literal("rotate") }),
  z.object({ action: z.literal("settings"), joinPolicy: z.enum(accessPolicies) }),
])

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/access">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId } = await params
  if (!UUID.test(communityId)) return NextResponse.json({ error: "Community not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to manage community access." }, { status: 401 })

  const input = actionSchema.safeParse(await request.json().catch(() => null))
  if (!input.success) return NextResponse.json({ error: "Choose a valid access policy." }, { status: 422 })
  const action = input.data

  if (action.action === "rotate") {
    const { error } = await db.rpc("rotate_community_invitation", { p_community_id: communityId })
    if (error) return NextResponse.json({ error: "Only the community owner can replace its invitation." }, { status: error.code === "42501" ? 403 : 422 })
  } else {
    const { data, error } = await db.from("communities")
      .update({ access_policy: action.joinPolicy }).eq("id", communityId).eq("owner_id", db.user.id).select("id").maybeSingle()
    if (error) return NextResponse.json({ error: "Could not update community access." }, { status: 422 })
    if (!data) return NextResponse.json({ error: "Only the community owner can change its access policy." }, { status: 403 })
  }
  return NextResponse.json({ message: action.action === "rotate" ? "Invitation replaced." : "Community access updated." })
}

