"use client"

import { ArrowDownIcon, ArrowUpIcon, PlusIcon, XIcon } from "lucide-react"
import { useState } from "react"

import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { Textarea } from "@/components/ui/textarea"
import { answerTypes, hasQuestionChoices, type QuestionInput } from "@/lib/community-input"

import { fieldClass, selectClass } from "./admission-fields"

export type QuestionDraft = Omit<QuestionInput, "options"> & { id: string; choices: string }

export function questionInput({ label, answerType, required, choices }: QuestionDraft): QuestionInput {
  const hasChoices = hasQuestionChoices(answerType)
  return { label, answerType, required, options: hasChoices ? choices.split("\n").map((value) => value.trim()).filter(Boolean) : [] }
}

export function QuestionEditor({ questions, onChange, limit, reorder = false }: {
  questions: QuestionDraft[]
  onChange: (questions: QuestionDraft[]) => void
  limit: number
  reorder?: boolean
}) {
  const update = (id: string, values: Partial<QuestionDraft>) => {
    onChange(questions.map((question) => question.id === id ? { ...question, ...values } : question))
  }

  function move(from: number, to: number) {
    const next = [...questions]
    const moved = next[from]
    next[from] = next[to]
    next[to] = moved
    onChange(next)
  }

  return (
    <div className="grid w-full gap-3">
      {questions.map((question, index) => (
        <fieldset key={question.id} className="grid gap-3 rounded-lg border p-3">
          <legend className="px-1 text-sm font-medium">Question {index + 1}</legend>
          <div className="flex items-end gap-2">
            <label className={`${fieldClass} flex-1`}>Question text
              <Input value={question.label} required maxLength={160}
                onChange={(event) => update(question.id, { label: event.target.value })} />
            </label>
            <Button type="button" variant="ghost" size="icon" aria-label={`Remove question ${index + 1}`}
              onClick={() => onChange(questions.filter(({ id }) => id !== question.id))}><XIcon /></Button>
          </div>
          {reorder && questions.length > 1 && (
            <div className="flex items-center gap-1">
              <Button type="button" variant="outline" size="icon" aria-label={`Move question ${index + 1} up`}
                disabled={index === 0} onClick={() => move(index, index - 1)}><ArrowUpIcon /></Button>
              <Button type="button" variant="outline" size="icon" aria-label={`Move question ${index + 1} down`}
                disabled={index === questions.length - 1} onClick={() => move(index, index + 1)}><ArrowDownIcon /></Button>
            </div>
          )}
          <label className={fieldClass}>Answer type
            <select className={selectClass} value={question.answerType} onChange={(event) =>
              update(question.id, { answerType: event.target.value as QuestionInput["answerType"] })}>
              {Object.entries(answerTypes).map(([value, label]) => <option value={value} key={value}>{label}</option>)}
            </select>
          </label>
          {hasQuestionChoices(question.answerType) && (
            <label className={fieldClass}>Choices
              <Textarea value={question.choices} onChange={(event) => update(question.id, { choices: event.target.value })}
                placeholder="One choice per line" required rows={3} maxLength={1660} />
            </label>
          )}
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" checked={question.required}
              onChange={(event) => update(question.id, { required: event.target.checked })} />
            Required answer
          </label>
        </fieldset>
      ))}
      <Button type="button" variant="outline" className="justify-self-start" disabled={questions.length >= limit}
        onClick={() => onChange([...questions, { id: crypto.randomUUID(), label: "", answerType: "short_text", choices: "", required: false }])}>
        <PlusIcon /> Add question
      </Button>
    </div>
  )
}

export function ExtraQuestions({ limit }: { limit: number }) {
  const [questions, setQuestions] = useState<QuestionDraft[]>([])
  return (
    <details className="w-full rounded-lg border p-3">
      <summary className="cursor-pointer text-sm font-medium">Group application questions ({questions.length}/{limit})</summary>
      <div className="mt-3">
        <QuestionEditor questions={questions} onChange={setQuestions} limit={limit} reorder />
        <input type="hidden" name="extraQuestions" value={JSON.stringify(questions.map(questionInput))} />
      </div>
    </details>
  )
}

