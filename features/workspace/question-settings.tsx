"use client"

import { useState } from "react"

import { Input } from "@/components/ui/input"

import { fieldClass } from "./admission-fields"
import { QuestionEditor, questionInput, type QuestionDraft } from "./question-editor"
import type { Question } from "./question-fields"
import { RecordForm } from "./record-form"

export function QuestionSettings({ endpoint, questions, extraQuestionLimit }: {
  endpoint: string
  questions: Question[]
  extraQuestionLimit: number | null
}) {
  const [drafts, setDrafts] = useState<QuestionDraft[]>(() => questions.map((question) => ({
    id: question.id,
    label: question.label,
    answerType: question.answer_type,
    choices: question.options.join("\n"),
    required: question.is_required,
  })))
  const [limit, setLimit] = useState(extraQuestionLimit)
  const existingIds = new Set(questions.map(({ id }) => id))
  const previous = {
    extraQuestionLimit,
    questions: questions.map((question) => ({
      id: question.id,
      label: question.label,
      answerType: question.answer_type,
      options: question.options,
      required: question.is_required,
    })),
  }
  const settings = {
    previous,
    extraQuestionLimit: limit,
    questions: drafts.map((draft) => ({
      ...questionInput(draft),
      id: existingIds.has(draft.id) ? draft.id : undefined,
    })),
  }

  return (
    <RecordForm endpoint={endpoint} label="Save questions">
      {limit !== null && (
        <label className={fieldClass}>Questions a group creator can add
          <Input type="number" min={0} max={10} step={1} value={limit}
            onChange={(event) => setLimit(Number(event.target.value))} required />
        </label>
      )}
      <QuestionEditor questions={drafts} onChange={setDrafts} limit={50} reorder />
      <input type="hidden" name="settings" value={JSON.stringify(settings)} />
    </RecordForm>
  )
}
