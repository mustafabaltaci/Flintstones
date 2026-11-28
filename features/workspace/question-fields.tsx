"use client"

import { Input } from "@/components/ui/input"
import { Textarea } from "@/components/ui/textarea"
import { type AnswerType } from "@/lib/community-input"
import type { FormAnswer } from "@/lib/form-answers"

import { fieldClass, selectClass } from "./admission-fields"

export type Question = {
  id: string
  group_type_id?: string
  label: string
  answer_type: AnswerType
  options: string[]
  is_required: boolean
}

export function QuestionFields({ questions, answers = [], profile = false }: {
  questions: Question[]
  answers?: FormAnswer[]
  profile?: boolean
}) {
  const values = new Map(answers.map(({ questionId, value }) => [questionId, value]))
  const prefix = profile ? "profile." : ""
  return questions.map((question) => {
    const { id, label, answer_type: type, options, is_required: required } = question
    const value = values.get(id)
    const initial = value !== undefined && !Array.isArray(value) ? String(value) : ""
    const name = `${prefix}answer.${id}`
    if (type === "multi_choice" || type === "single_choice") {
      const multiple = type === "multi_choice"
      return (
        <fieldset key={id} className="grid w-full gap-2 text-sm">
          <legend className="mb-2 font-medium">{label}{required && " (required)"}</legend>
          {options.map((option) => (
            <label key={option} className="flex items-center gap-2">
              <input type={multiple ? "checkbox" : "radio"} name={multiple ? `${name}[]` : name} value={option}
                required={!multiple && required}
                defaultChecked={Array.isArray(value) ? value.includes(option) : initial === option} />
              <span className="wrap-anywhere">{option}</span>
            </label>
          ))}
        </fieldset>
      )
    }

    const displayLabel = <>{label}{required && <span className="font-normal text-muted-foreground"> (required)</span>}</>
    if (type === "dropdown" || type === "scale") {
      const scale = type === "scale"
      return (
        <label key={id} className={`${fieldClass} w-full`}>
          <span>{displayLabel}</span>
          <select name={scale ? `${prefix}scale.${id}` : name} defaultValue={initial} required={required} className={selectClass}>
            <option value="">Select an answer</option>
            {(scale ? ["1", "2", "3", "4", "5"] : options).map((option) => <option key={option} value={option}>{option}</option>)}
          </select>
        </label>
      )
    }

    return (
      <label key={id} className={`${fieldClass} w-full`}>
        <span>{displayLabel}</span>
        {type === "long_text"
          ? <Textarea name={name} maxLength={2000} rows={4} defaultValue={initial} required={required} />
          : <Input name={type === "number" ? `${prefix}number.${id}` : name}
            type={type === "date" || type === "time" || type === "number" ? type : "text"}
            maxLength={type === "short_text" ? 300 : undefined}
            min={type === "date" ? "0001-01-01" : undefined} max={type === "date" ? "9999-12-31" : undefined}
            step={type === "number" ? "any" : undefined} defaultValue={initial} required={required} />}
      </label>
    )
  })
}
