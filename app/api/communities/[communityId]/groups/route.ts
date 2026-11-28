import { NextResponse } from "next/server"
import { z } from "zod"

import { accessPolicies, questionSchema } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { answerField, formAnswers, UUID } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const groupInput = z.object({
  groupTypeId: z.uuid(),
  name: z.string().trim().max(60).default(""),
  joinPolicy: z.enum(accessPolicies).default("approval"),
  extraQuestions: z.string().max(20000).default("[]"),
}).catchall(answerField)

const extraQuestionsSchema = z.array(questionSchema).max(10)

export async function POST(request: Request, { params }: RouteContext<"/api/communities/[communityId]/groups">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { communityId } = await params
  if (!UUID.test(communityId)) return NextResponse.json({ error: "Community not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to create a group." }, { status: 401 })
  const input = groupInput.safeParse(await request.json().catch(() => null))
  if (!input.success) return NextResponse.json({ error: "Check the group name and answers." }, { status: 422 })

  const { groupTypeId, name, joinPolicy, extraQuestions, ...fields } = input.data
  let draft: unknown
  try {
    draft = JSON.parse(extraQuestions)
  } catch {
    return NextResponse.json({ error: "Check the extra questions." }, { status: 422 })
  }
  const questions = extraQuestionsSchema.safeParse(draft)
  if (!questions.success) {
    return NextResponse.json({ error: "Complete each extra question. Choice questions need 2–20 distinct choices." }, { status: 422 })
  }

  const { data: payload, error } = await db.rpc("create_group_as_participant", {
    p_community_id: communityId,
    p_group_type_id: groupTypeId,
    p_name: name,
    p_answers: formAnswers(fields),
    p_extra_questions: questions.data,
    p_join_policy: joinPolicy,
  })
  const data = payload as { id: string } | null
  if (error || !data?.id) {
    console.error("Group setup failed", { code: error?.code })
    if (error?.code === "23505") return NextResponse.json({ error: "You already belong to a group in this community." }, { status: 409 })
    return NextResponse.json({ error: "Could not create the group. Check the name, required answers and question limit." }, { status: 422 })
  }

  return NextResponse.json({ href: `/groups/${data.id}` }, { status: 201 })
}

