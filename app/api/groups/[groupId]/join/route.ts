import { NextResponse } from "next/server"

import { createClient } from "@/lib/database/server"
import { answerFieldsSchema, formAnswers, UUID } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

export async function POST(request: Request, { params }: RouteContext<"/api/groups/[groupId]/join">) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const { groupId } = await params
  if (!UUID.test(groupId)) return NextResponse.json({ error: "Group not found." }, { status: 404 })
  const db = await createClient()
  if (!db.user) return NextResponse.json({ error: "Sign in to join this group." }, { status: 401 })
  const answers = answerFieldsSchema.safeParse(await request.json().catch(() => null))
  if (!answers.success) return NextResponse.json({ error: "Check your answers." }, { status: 422 })

  const { data: group, error: lookupError } = await db.from("community_groups")
    .select("join_policy,is_open").eq("id", groupId).maybeSingle()
  if (lookupError) return NextResponse.json({ error: "Could not check how to join the group." }, { status: 503 })
  if (!group) return NextResponse.json({ error: "Group not found." }, { status: 404 })
  if (!group.is_open) return NextResponse.json({ error: "This group is closed to new members." }, { status: 409 })
  if (group.join_policy === "invite") return NextResponse.json({ error: "Open the group's invitation link to join." }, { status: 403 })

  const approval = group.join_policy === "approval"
  const { error } = await db.rpc(approval ? "request_community_group_join" : "join_open_community_group", {
    p_group_id: groupId, p_answers: formAnswers(answers.data),
  })
  if (error?.code === "23505") return NextResponse.json({ error: "You already belong to a group or have a pending request." }, { status: 409 })
  if (error?.code === "23514") return NextResponse.json({ error: "This group has reached capacity." }, { status: 409 })
  if (error) return NextResponse.json({ error: "Could not join this group. Check that it has room and that you answered every required question." }, { status: 422 })

  return approval ? NextResponse.json({ message: "Your request is waiting for approval." }, { status: 202 }) : NextResponse.json({})
}

