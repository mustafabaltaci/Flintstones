import { NextResponse } from "next/server"
import { z } from "zod"

import { profileSchema } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { answerField, formAnswers } from "@/lib/form-answers"
import { COMMUNITY_TOKEN } from "@/lib/invitations"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const join = profileSchema.extend({ token: z.string().regex(COMMUNITY_TOKEN) }).catchall(answerField)

export async function POST(request: Request) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to accept your invitation." }, { status: 401 })
  const input = join.safeParse(await request.json().catch(() => null))
  if (!input.success) return NextResponse.json({ error: "Check your invitation and profile." }, { status: 422 })

  const { token, displayName, ageRange, note, ...fields } = input.data
  const { data: payload, error } = await db.rpc("join_community_by_invite", {
    p_token: token.toLowerCase(), p_display_name: displayName, p_age_range: ageRange, p_note: note,
    p_profile_answers: formAnswers(fields, true),
  })
  const data = payload as { status: "member" | "pending"; communityId: string } | null
  if (error || !data) return NextResponse.json({ error: "Could not accept this invitation. Check your profile and required answers." }, { status: error?.code === "P0002" ? 404 : 422 })
  return data.status === "pending"
    ? NextResponse.json({ message: "Your request is waiting for approval." }, { status: 202 })
    : NextResponse.json({ href: `/communities/${data.communityId}` })
}

