import { z } from "zod"

import { createClient } from "@/lib/database/server"
import { answerField, formAnswers, UUID } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const inputSchema = z.object({
  decision: z.enum(["accepted", "declined"]),
}).catchall(answerField)

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/invitations/[invitationId]">) {
  if (!isSameOriginRequest(request)) return Response.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId, invitationId } = await params
  if (!UUID.test(communityId) || !UUID.test(invitationId)) return Response.json({ error: "Invitation not found." }, { status: 404 })

  const db = await createClient()
  if (!db.user) return Response.json({ error: "Sign in to respond to the invitation." }, { status: 401 })
  const input = inputSchema.safeParse(await request.json().catch(() => null))
  if (!input.success) return Response.json({ error: "Choose to accept or decline the invitation." }, { status: 422 })

  const { decision, ...fields } = input.data
  const { data, error } = await db.rpc("respond_to_community_group_invitation", {
    p_community_id: communityId, p_invitation_id: invitationId,
    p_decision: decision, p_answers: decision === "accepted" ? formAnswers(fields) : [],
  })
  if (error?.code === "P0002" || error?.code === "42501") return Response.json({ error: "Invitation not found." }, { status: 404 })
  if (error?.code === "23505") return Response.json({ error: "You already belong to a group in this community." }, { status: 409 })
  if (error?.code === "23514") return Response.json({ error: "The group is closed or full." }, { status: 409 })
  if (error) return Response.json({ error: decision === "accepted" ? "Check your required answers and whether this invitation is still pending." : "This invitation can no longer be declined." }, { status: 422 })
  const result = data as { groupId?: string } | null
  return result?.groupId
    ? Response.json({ message: "Invitation accepted." })
    : Response.json({ message: "Invitation declined." })
}
