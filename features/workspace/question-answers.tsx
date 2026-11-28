import type { FormAnswer } from "@/lib/form-answers"

export function QuestionAnswers({ answers, labels }: { answers: FormAnswer[]; labels: ReadonlyMap<string, string> }) {
  if (answers.length === 0) return null

  return (
    <dl className="grid gap-3 text-sm">
      {answers.map(({ questionId, value }) => (
        <div className="wrap-anywhere" key={questionId}>
          <dt className="font-medium">{labels.get(questionId) ?? "Earlier question"}</dt>
          <dd className="whitespace-pre-wrap text-muted-foreground">{Array.isArray(value) ? value.join(", ") : value}</dd>
        </div>
      ))}
    </dl>
  )
}
