import { NextResponse } from "next/server"
import { z } from "zod"

import { accessPolicies } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/database/workspace"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const actionSchema = z.discriminatedUnion("action", [
  z.object({ action: z.literal("rotate") }),
  z.object({ action: z.literal("settings"), joinPolicy: z.enum(accessPolicies), recruitment: z.enum(["open", "closed"]) }),
])

export async function POST(request: Request, { params }: RouteContext<"/api/groups/[groupId]/access">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { groupId } = await params
  if (!UUID.test(groupId)) return NextResponse.json({ error: "Group not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to manage group access." }, { status: 401 })
  const result = actionSchema.safeParse(await request.json().catch(() => null))
  if (!result.success) return NextResponse.json({ error: "Choose valid access settings." }, { status: 422 })

  const { data: group, error: lookupError } = await db.from("community_groups").select("community_id").eq("id", groupId).maybeSingle()
  if (lookupError) return NextResponse.json({ error: "Could not load group access." }, { status: 503 })
  if (!group) return NextResponse.json({ error: "Group not found." }, { status: 404 })
  const args = { p_community_id: group.community_id, p_group_id: groupId }
  const input = result.data
  const { error } = input.action === "rotate"
    ? await db.rpc("rotate_community_group_invitation", args)
    : await db.rpc("update_community_group_access", { ...args, p_join_policy: input.joinPolicy, p_is_open: input.recruitment === "open" })
  if (error?.code === "42501") return NextResponse.json({ error: "You do not have permission to manage this group." }, { status: 403 })
  if (error?.code === "23514") return NextResponse.json({ error: "A full group cannot reopen recruitment." }, { status: 409 })
  if (error) return NextResponse.json({ error: "Could not update group access." }, { status: 422 })
  return NextResponse.json({ message: input.action === "rotate" ? "Invitation replaced." : "Group access updated." })
}

