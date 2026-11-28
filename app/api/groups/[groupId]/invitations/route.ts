import { z } from "zod"

import { createClient } from "@/lib/database/server"
import { UUID } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const inputSchema = z.object({ memberId: z.uuid() })

export async function POST(request: Request, { params }: RouteContext<"/api/groups/[groupId]/invitations">) {
  if (!isSameOriginRequest(request)) return Response.json({ error: "Invalid request origin." }, { status: 403 })
  const { groupId } = await params
  if (!UUID.test(groupId)) return Response.json({ error: "Group not found." }, { status: 404 })

  const db = await createClient()
  if (!db.user) return Response.json({ error: "Sign in to send an invitation." }, { status: 401 })
  const input = inputSchema.safeParse(await request.json().catch(() => null))
  if (!input.success) return Response.json({ error: "Choose a community member." }, { status: 422 })

  const { error } = await db.rpc("send_community_group_invitation", {
    p_group_id: groupId, p_member_id: input.data.memberId,
  })
  if (error?.code === "42501") return Response.json({ error: "Only this group’s leader can invite people." }, { status: 403 })
  if (error?.code === "P0002") return Response.json({ error: "Group or community member not found." }, { status: 404 })
  if (error?.code === "23505") return Response.json({ error: "This person is already in a group." }, { status: 409 })
  if (error?.code === "23514") return Response.json({ error: "This group is closed or full." }, { status: 409 })
  if (error) return Response.json({ error: "Could not send the invitation." }, { status: 422 })
  return Response.json({ message: "Invitation sent." }, { status: 201 })
}
