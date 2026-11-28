import { answerFieldsSchema, formAnswers, UUID } from "@/lib/form-answers"
import { createClient } from "@/lib/database/server"
import { isSameOriginRequest } from "@/lib/same-origin-request"

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/profile">) {
  if (!isSameOriginRequest(request)) return Response.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId } = await params
  if (!UUID.test(communityId)) return Response.json({ error: "Community not found." }, { status: 404 })

  const db = await createClient()
  if (!db.user) return Response.json({ error: "Sign in to update your profile." }, { status: 401 })
  const input = answerFieldsSchema.safeParse(await request.json().catch(() => null))
  if (!input.success) return Response.json({ error: "Check your answers." }, { status: 422 })

  const { error } = await db.rpc("save_community_profile_answers", {
    p_community_id: communityId, p_answers: formAnswers(input.data, true),
  })
  if (error?.code === "42501") return Response.json({ error: "Join this community to update your profile." }, { status: 403 })
  if (error) return Response.json({ error: "Check your required answers and try again." }, { status: 422 })
  return Response.json({ message: "Profile saved." })
}
