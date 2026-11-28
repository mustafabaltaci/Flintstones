import { z } from "zod"

export const accessPolicies = ["open", "approval", "invite"] as const
export type AccessPolicy = typeof accessPolicies[number]
export const accessLabels: Record<AccessPolicy, string> = {
  open: "Open",
  approval: "Approval required",
  invite: "Invitation only",
}

export const ageRanges = {
  "18_24": "18–24",
  "25_34": "25–34",
  "35_44": "35–44",
  "45_54": "45–54",
  "55_plus": "55+",
} as const

export const profileSchema = z.object({
  displayName: z.string().trim().min(1).max(60),
  ageRange: z.enum(["", ...Object.keys(ageRanges) as (keyof typeof ageRanges)[]]).default(""),
  note: z.string().trim().max(160).default(""),
})

export const answerTypes = {
  short_text: "Short text",
  long_text: "Paragraph",
  dropdown: "Dropdown",
  number: "Number",
  date: "Date",
  time: "Time",
  single_choice: "Single choice",
  multi_choice: "Multiple choice",
  scale: "Scale from 1 to 5",
} as const

export type AnswerType = keyof typeof answerTypes

export function hasQuestionChoices(type: AnswerType) {
  return type === "single_choice" || type === "multi_choice" || type === "dropdown"
}

export const questionSchema = z.object({
  label: z.string().trim().min(1).max(160),
  answerType: z.enum(Object.keys(answerTypes) as [keyof typeof answerTypes, ...(keyof typeof answerTypes)[]]),
  options: z.array(z.string().trim().min(1).max(80)).max(20),
  required: z.boolean(),
}).refine(
  ({ answerType, options }) => hasQuestionChoices(answerType)
    ? options.length >= 2 && new Set(options).size === options.length
    : options.length === 0,
  "Choice questions need 2–20 distinct choices.",
)

export type QuestionInput = z.input<typeof questionSchema>
export const groupIcons = ["✳", "◈", "⌘", "⌂", "⚡", "◎"] as const
export const defaultCommunityColors = { background: "#f0f3e9", accent: "#347a69" }

export function communityTextColor(hex: string) {
  const components = [1, 3, 5].map((offset) => parseInt(hex.slice(offset, offset + 2), 16) / 255)
  const [r, g, b] = components.map((channel) => channel <= 0.04045 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.179 ? "black" : "white"
}

export const colorSchema = z.string().regex(/^#[0-9a-f]{6}$/i)
export const assetPathPattern = /^[0-9a-f-]{36}\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.webp$/i

export const groupTypeSchema = z.object({
  name: z.string().trim().min(1).max(40),
  min: z.number().int().min(1).max(100),
  max: z.number().int().min(1).max(100),
  naming: z.enum(["numbered", "optional"]),
  icon: z.enum(groupIcons),
  color: colorSchema,
  bannerPath: z.string().regex(assetPathPattern).optional(),
  extraQuestionLimit: z.number().int().min(0).max(10),
  questions: z.array(questionSchema).max(50),
}).refine(({ min, max }) => min <= max, "Minimum members cannot exceed capacity.")

export type GroupTypeInput = z.input<typeof groupTypeSchema>

export function defaultGroupType(): GroupTypeInput {
  return {
    name: "Group", min: 2, max: 5, naming: "numbered",
    icon: "✳", color: "#b8d8bd", extraQuestionLimit: 10, questions: [],
  }
}
