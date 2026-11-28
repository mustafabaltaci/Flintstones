import { NextResponse } from "next/server"
import { z } from "zod"

import { accessPolicies, assetPathPattern, colorSchema, defaultGroupType, groupTypeSchema, profileSchema, questionSchema } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { categories } from "@/lib/database/workspace"
import { formAnswerSchema } from "@/lib/form-answers"
import { isSameOriginRequest } from "@/lib/same-origin-request"

const setup = z.object({
  name: z.string().trim().min(2).max(70),
  category: z.enum(Object.keys(categories) as [keyof typeof categories, ...(keyof typeof categories)[]]),
  categoryDetail: z.string().trim().max(60).default(""),
  setupMode: z.enum(["standard", "custom"]).default("standard"),
  accessPolicy: z.enum(accessPolicies).default("open"),
  bannerPath: z.string().regex(assetPathPattern).optional(),
  backgroundColor: colorSchema.optional(),
  accentColor: colorSchema.optional(),
  groupTypes: z.array(groupTypeSchema).min(1).max(8).optional(),
  capacity: z.coerce.number().int().min(1).max(100).optional(),
  ownerProfile: profileSchema.optional(),
  profileQuestions: z.array(questionSchema.safeExtend({ id: z.uuid() })).max(50).default([]),
  profileAnswers: z.array(formAnswerSchema).max(50).default([]),
}).refine(({ category, categoryDetail }) => category !== "other" || categoryDetail.length >= 2)
  .refine(({ setupMode, groupTypes, capacity }) =>
    setupMode === "standard" ? (groupTypes ? groupTypes.length === 1 : capacity !== undefined) : !!groupTypes,
  )

export async function POST(request: Request) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 })
  const db = await createClient()
  const { user } = db
  if (!user) return NextResponse.json({ error: "Sign in to create a community." }, { status: 401 })

  const result = setup.safeParse(await request.json().catch(() => null))
  if (!result.success) {
    return NextResponse.json({ error: "Check the community details, profile and group types." }, { status: 422 })
  }

  const { name, category, categoryDetail, setupMode, accessPolicy, capacity, bannerPath, backgroundColor, accentColor, ownerProfile, profileQuestions, profileAnswers } = result.data
  const max = capacity ?? 5
  const groupTypes = result.data.groupTypes ?? [{ ...defaultGroupType(), min: Math.min(2, max), max }]
  const paths = [bannerPath, ...groupTypes.map((type) => type.bannerPath)]
  if (paths.some((path) => path && !path.startsWith(user.id + "/"))) {
    return NextResponse.json({ error: "Upload the banners from your own account." }, { status: 422 })
  }

  const { data: payload, error } = await db.rpc("create_community_with_profile_questions", {
    p_questions: profileQuestions,
    p_profile_answers: profileAnswers,
    p_payload: {
      name,
      category,
      categoryDetail: category === "other" ? categoryDetail : null,
      setupMode,
      accessPolicy,
      bannerPath,
      backgroundColor,
      accentColor,
      groupTypes: groupTypes.map(({ name, min, max, naming, icon, color, bannerPath, extraQuestionLimit }, order) => ({
        clientId: String(order), name, min, max, valid: min, order,
        naming: setupMode === "standard" ? "numbered" : naming,
        icon, color, bannerPath,
        extraQuestionLimit,
      })),
      questions: setupMode === "standard" ? [] : groupTypes.flatMap(({ questions }, typeIndex) =>
        questions.map((question, order) => ({ ...question, audience: "shared", groupClientId: String(typeIndex), order })),
      ),
      ownerProfile: ownerProfile ?? {
        displayName: user.name.trim().slice(0, 60) || "Owner",
      },
    },
  })

  const data = payload as { id: string } | null
  if (error || !data?.id) {
    console.error("Community setup failed", { code: error?.code })
    const message = error?.code === "22023" ? "Check the community form and answer every required profile question." : "Could not create the community. Try again."
    return NextResponse.json({ error: message }, { status: 422 })
  }
  return NextResponse.json({ href: `/communities/${data.id}` }, { status: 201 })
}

