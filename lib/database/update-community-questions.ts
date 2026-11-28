import { NextResponse } from "next/server"
import { z } from "zod"

import { questionSchema } from "@/lib/community-input"
import { isSameOriginRequest } from "@/lib/same-origin-request"
import { UUID } from "@/lib/form-answers"

import { createClient } from "./server"

const questionList = z.array(questionSchema.safeExtend({ id: z.uuid().optional() })).max(50)
const limitSchema = z.number().int().min(0).max(10).nullable()
const settings = z.object({
  previous: z.object({
    extraQuestionLimit: limitSchema,
    questions: z.array(z.object({
      id: z.uuid(),
      label: z.string(),
      answerType: z.string(),
      options: z.array(z.string()),
      required: z.boolean(),
    })).max(50),
  }),
  extraQuestionLimit: limitSchema,
  questions: questionList,
})

export async function updateCommunityQuestions(request: Request, communityId: string, groupTypeId: string | null) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  if (!UUID.test(communityId) || (groupTypeId !== null && !UUID.test(groupTypeId))) {
    return NextResponse.json({ error: "Form not found." }, { status: 404 })
  }
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to manage questions." }, { status: 401 })
  const body = await request.json().catch(() => null) as { settings?: unknown } | null
  if (typeof body?.settings !== "string" || body.settings.length > 350_000) {
    return NextResponse.json({ error: "Check the question settings." }, { status: 422 })
  }

  let raw: unknown
  try {
    raw = JSON.parse(body.settings)
  } catch {
    return NextResponse.json({ error: "Check the question settings." }, { status: 422 })
  }
  const parsed = settings.safeParse(raw)
  if (!parsed.success) {
    const issue = parsed.error.issues.find(({ path }) => path[0] === "questions" && typeof path[1] === "number")
    const error = issue ? `Check question ${Number(issue.path[1]) + 1}. Choice questions need 2–20 distinct choices.` : "Check the question limit and form."
    return NextResponse.json({ error }, { status: 422 })
  }
  const { previous, questions, extraQuestionLimit } = parsed.data
  const { error } = await db.rpc("update_community_questions", {
    p_community_id: communityId,
    p_group_type_id: groupTypeId,
    p_expected: previous,
    p_questions: questions,
    p_extra_question_limit: extraQuestionLimit,
  })

  if (error?.code === "42501") return NextResponse.json({ error: "Only community owners and managers can edit questions." }, { status: 403 })
  if (error?.code === "P0002") return NextResponse.json({ error: "Form not found." }, { status: 404 })
  if (error?.code === "40001") {
    return NextResponse.json({ error: "Someone saved this form while you were editing. Copy any unsaved edits and reload the page." }, { status: 409 })
  }
  if (error?.code === "22023") return NextResponse.json({ error: "Check the questions and their choices." }, { status: 422 })
  if (error) {
    console.error("Could not save community questions", { code: error.code })
    return NextResponse.json({ error: "Could not save the questions. Try again." }, { status: 503 })
  }
  return NextResponse.json({ message: "Questions saved." })
}
