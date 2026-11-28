import { z } from "zod"

export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
export const answerField = z.union([z.string().max(2000), z.array(z.string().max(80)).max(20)])
export const answerFieldsSchema = z.record(z.string(), answerField)
export const formAnswerSchema = z.object({
  questionId: z.uuid(),
  value: z.union([z.string().max(2000), z.array(z.string().max(80)).max(20), z.number()]),
})
export type FormAnswer = z.infer<typeof formAnswerSchema>
type AnswerFields = z.infer<typeof answerFieldsSchema>

export function recordFormData(form: FormData) {
  const data: AnswerFields = Object.create(null)
  for (const [key, value] of form) {
    if (typeof value !== "string") continue
    data[key] = key.endsWith("[]") ? form.getAll(key).filter((entry): entry is string => typeof entry === "string") : value
  }
  return data
}

export function formAnswers(input: AnswerFields, profile = false): FormAnswer[] {
  const prefix = "profile."
  return Object.entries(input).flatMap<FormAnswer>(([key, value]) => {
    if (profile !== key.startsWith(prefix)) return []
    const field = profile ? key.slice(prefix.length) : key
    const [kind, questionId, remainder] = field.replace(/\[\]$/, "").split(".")
    if (remainder !== undefined || !questionId || !UUID.test(questionId)) return []
    if (kind === "scale" || kind === "number") {
      if (typeof value !== "string" || !value.trim()) return []
      const number = Number(value)
      return Number.isFinite(number) ? [{ questionId, value: number }] : []
    }
    const answer = typeof value === "string" ? value.trim() : value
    return kind === "answer" && answer.length ? [{ questionId, value: answer }] : []
  })
}
