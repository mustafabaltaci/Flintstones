import { NextResponse } from "next/server"
import { z } from "zod"

import { profileSchema } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { communityMembership } from "@/lib/database/workspace"
import { answerField, formAnswers } from "@/lib/form-answers"
import { COMMUNITY_TOKEN } from "@/lib/invitations"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const join = profileSchema.partial().extend({ token: z.string().regex(COMMUNITY_TOKEN) })
  .catchall(answerField)

export async function POST(request: Request) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to accept your invitation." }, { status: 401 })
  const input = join.safeParse(await request.json().catch(() => null))
  if (!input.success) return NextResponse.json({ error: "Check your profile and answers." }, { status: 422 })

  const { token, displayName, ageRange, note, ...fields } = input.data
  const { data: preview, error: lookupError } = await db.rpc("get_group_invitation", { p_token: token.toLowerCase() })
  if (lookupError) return NextResponse.json({ error: "Could not check your invitation." }, { status: 503 })
  const invite = preview as { id: string; communityId: string } | null
  if (!invite?.id) return NextResponse.json({ error: "This invitation is invalid or has been replaced." }, { status: 404 })

  const membership = await communityMembership(db, invite.communityId)
  if (membership?.group_id === invite.id) return NextResponse.json({ href: `/groups/${invite.id}` })
  if (membership?.group_id) return NextResponse.json({ error: "You already belong to another group in this community." }, { status: 409 })

  const existing = membership ? await db.from("community_members").select("display_name,age_range,note").eq("id", membership.member_id).single() : null
  if (existing?.error) return NextResponse.json({ error: "Could not read your community profile." }, { status: 503 })
  const profile = existing?.data
  if (!profile && !displayName) return NextResponse.json({ error: "Enter the name you want members to see." }, { status: 422 })

  const { data, error } = await db.rpc("accept_community_group_invite", {
    p_token: token.toLowerCase(),
    p_display_name: profile?.display_name ?? displayName,
    p_age_range: profile ? profile.age_range ?? "" : ageRange ?? "",
    p_note: profile ? profile.note ?? "" : note ?? "",
    p_answers: formAnswers(fields),
    p_profile_answers: formAnswers(fields, true),
  })
  const membershipResult = data as { groupId: string } | null
  if (error?.code === "42501") return NextResponse.json({ error: "This community must approve your membership before you can join the group." }, { status: 403 })
  if (error?.code === "P0002") return NextResponse.json({ error: "This invitation is invalid or the group is closed." }, { status: 404 })
  if (error?.code === "23514") return NextResponse.json({ error: "This group has reached capacity." }, { status: 409 })
  if (error?.code === "23505") return NextResponse.json({ error: "You already belong to another group in this community." }, { status: 409 })
  if (error || !membershipResult?.groupId) return NextResponse.json({ error: "Could not accept the invitation. Check your required answers." }, { status: 422 })

  return NextResponse.json({ href: `/groups/${membershipResult.groupId}` })
}

