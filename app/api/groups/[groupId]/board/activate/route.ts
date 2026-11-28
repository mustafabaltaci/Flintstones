import { NextResponse } from "next/server"

import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/database/workspace"
import { isSameOriginRequest } from "@/lib/same-origin-request"

export async function POST(request: Request, { params }: RouteContext<"/api/groups/[groupId]/board/activate">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { groupId } = await params
  if (!UUID.test(groupId)) return NextResponse.json({ error: "Group not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to create a task board." }, { status: 401 })
  const { error } = await db.rpc("add_community_group_workspaces", { p_group_id: groupId, p_workspace_types: ["board"] })
  if (error) return NextResponse.json({ error: "Could not create the task board." }, { status: error.code === "42501" ? 403 : 422 })
  return NextResponse.json({ href: `/tasks/${groupId}` })
}
