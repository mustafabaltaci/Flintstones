"use client"

import { ArrowLeftIcon, ArrowRightIcon, PlusIcon, XIcon } from "lucide-react"
import { useRouter } from "next/navigation"
import { useRef, useState, type FormEvent } from "react"

import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { accessLabels, communityTextColor, defaultCommunityColors, defaultGroupType, groupIcons, groupTypeSchema, questionSchema, type AccessPolicy, type GroupTypeInput } from "@/lib/community-input"
import { formAnswers, recordFormData, type FormAnswer } from "@/lib/form-answers"
import { categories, categoryLabel } from "@/lib/database/workspace"

import { AdmissionSelect, CommunityProfileFields, fieldClass, selectClass } from "./admission-fields"
import { Banner, BannerInput } from "./banner-input"
import { QuestionEditor, questionInput, type QuestionDraft } from "./question-editor"
import { QuestionFields } from "./question-fields"

type GroupDraft = Omit<GroupTypeInput, "questions"> & { id: number; questions: QuestionDraft[] }
const steps = ["Community details", "Group setup", "Community questions", "Your profile", "Review"] as const
const profileStep = 3
const reviewStep = 4
const modes = {
  standard: { name: "Standard", description: "One group type with automatic numbering." },
  custom: { name: "Custom", description: "Multiple group types with their own names, questions and limits." },
} as const
const newGroup = (id: number): GroupDraft => ({ ...defaultGroupType(), id, questions: [] })

export function CommunityBuilder({ initialName }: { initialName: string }) {
  const router = useRouter()
  const nextGroupId = useRef(2)
  const headingRef = useRef<HTMLHeadingElement>(null)
  const [step, setStep] = useState(0)
  const [mode, setMode] = useState<keyof typeof modes>("standard")
  const [name, setName] = useState("")
  const [category, setCategory] = useState("")
  const [categoryDetail, setCategoryDetail] = useState("")
  const [accessPolicy, setAccessPolicy] = useState<AccessPolicy>("approval")
  const [bannerPath, setBannerPath] = useState<string>()
  const [backgroundColor, setBackgroundColor] = useState(defaultCommunityColors.background)
  const [accentColor, setAccentColor] = useState(defaultCommunityColors.accent)
  const [standard, setStandard] = useState<GroupDraft>(() => newGroup(0))
  const [custom, setCustom] = useState<GroupDraft[]>(() => [newGroup(1)])
  const [profile, setProfile] = useState({ displayName: initialName, ageRange: "", note: "" })
  const [profileQuestions, setProfileQuestions] = useState<QuestionDraft[]>([])
  const [profileAnswers, setProfileAnswers] = useState<FormAnswer[]>([])
  const [uploads, setUploads] = useState(0)
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState("")
  const types = mode === "standard" ? [standard] : custom

  function uploadState(uploading: boolean) {
    setUploads((current) => current + (uploading ? 1 : -1))
  }

  function goTo(next: number) {
    setError("")
    setStep(next)
    requestAnimationFrame(() => headingRef.current?.focus())
  }

  function readProfile(form: HTMLFormElement) {
    const fields = new FormData(form)
    setProfileAnswers(formAnswers(recordFormData(fields), true))
    setProfile({
      displayName: String(fields.get("displayName") ?? "").trim(),
      ageRange: String(fields.get("ageRange") ?? ""),
      note: String(fields.get("note") ?? "").trim(),
    })
  }

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (uploads || saving) return
    setError("")
    if (step === 0 && (name.trim().length < 2 || (category === "other" && categoryDetail.trim().length < 2))) {
      setError("Use at least two characters for the name and the Other category description.")
      return
    }

    const groupTypes = types.map((type) => ({ ...type, questions: type.questions.map(questionInput) }))
    if (step === 1) {
      const invalid = groupTypes.find((type) => !groupTypeSchema.safeParse(type).success)
      if (invalid) {
        setError(`Check ${invalid.name.trim() || "the group type"}. The minimum must fit its capacity and choice questions need at least two distinct choices.`)
        return
      }
    }
    const profileForm = profileQuestions.map((question) => ({ id: question.id, ...questionInput(question) }))
    if (step === 2 && profileForm.some((question) => !questionSchema.safeParse(question).success)) {
      setError("Check each community question. Choice questions need 2–20 distinct choices.")
      return
    }
    if (step === profileStep) {
      readProfile(event.currentTarget)
      if (!String(new FormData(event.currentTarget).get("displayName") ?? "").trim()) {
        setError("Enter the name you want members to see.")
        return
      }
    }
    if (step < reviewStep) {
      goTo(step + 1)
      return
    }

    setSaving(true)
    try {
      const response = await fetch("/api/communities", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name, category, categoryDetail, accessPolicy, setupMode: mode,
          bannerPath, backgroundColor, accentColor, groupTypes, ownerProfile: profile,
          profileQuestions: profileForm, profileAnswers,
        }),
      })
      const result = await response.json() as { href?: string; error?: string }
      if (!response.ok || !result.href) throw new Error(result.error || "Could not create the community.")
      router.push(result.href)
      router.refresh()
    } catch (reason) {
      setError(reason instanceof Error ? reason.message : "Could not create the community. Try again.")
      setSaving(false)
    }
  }

  return (
    <div className="grid max-w-5xl gap-5 lg:grid-cols-[13rem_minmax(0,1fr)]">
      <ol aria-label="Setup steps" className="grid grid-cols-5 gap-1 self-start lg:grid-cols-1 lg:gap-0 lg:divide-y lg:rounded-xl lg:border lg:bg-card lg:p-2">
        {steps.map((label, index) => (
          <li key={label} aria-current={step === index ? "step" : undefined}
            className={`flex min-w-0 flex-col items-start gap-1 border-t-2 px-1 pt-2 text-xs lg:flex-row lg:items-center lg:gap-3 lg:border-t-0 lg:p-3 lg:text-sm ${step === index ? "border-primary text-foreground" : "border-border text-muted-foreground"}`}>
            <span className={`flex size-6 shrink-0 items-center justify-center rounded-full text-xs font-medium ${step === index ? "bg-primary text-primary-foreground" : "bg-muted"}`}>
              {index + 1}
            </span><span className="wrap-anywhere">{label}</span>
          </li>
        ))}
      </ol>

      <form className="min-w-0 rounded-xl border bg-card p-4 sm:p-6" onSubmit={submit}>
        <h2 ref={headingRef} tabIndex={-1} className="mb-5 font-heading text-xl font-semibold outline-none">{steps[step]}</h2>
        <div className="grid gap-5">
          {step === 0 && (
            <>
              <label className={fieldClass}>Community name
                <Input value={name} minLength={2} maxLength={70} required onChange={(event) => setName(event.target.value)} />
              </label>
              <div className="grid gap-4 sm:grid-cols-2">
                <label className={fieldClass}>Category
                  <select className={selectClass} value={category} required onChange={(event) => setCategory(event.target.value)}>
                    <option value="" disabled>Choose a category</option>
                    {Object.entries(categories).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
                  </select>
                </label>
                <label className={fieldClass}>Community access
                  <AdmissionSelect value={accessPolicy} onChange={setAccessPolicy} />
                </label>
              </div>
              {category === "other" && (
                <label className={fieldClass}>Category description
                  <Input value={categoryDetail} minLength={2} maxLength={60} required onChange={(event) => setCategoryDetail(event.target.value)} />
                </label>
              )}
              <BannerInput label="Community banner (optional)" path={bannerPath} onChange={setBannerPath} onUploading={uploadState} />
            </>
          )}

          {step === 1 && (
            <>
              <fieldset className="grid gap-2 sm:grid-cols-2" disabled={uploads > 0}>
                <legend className="mb-2 text-sm font-medium">Setup type</legend>
                {(Object.keys(modes) as (keyof typeof modes)[]).map((value) => (
                  <label key={value} className={`grid cursor-pointer grid-cols-[auto_1fr] items-start gap-x-2 gap-y-1 rounded-lg border p-3 ${mode === value ? "border-primary bg-primary/5" : ""}`}>
                    <input className="mt-1" type="radio" name="setupMode" value={value} checked={mode === value} onChange={() => setMode(value)} />
                    <strong className="text-sm">{modes[value].name}</strong>
                    <span className="col-start-2 text-sm text-muted-foreground">{modes[value].description}</span>
                  </label>
                ))}
              </fieldset>
              {types.map((type, index) => (
                <GroupTypeEditor key={type.id} type={type} title={mode === "custom" ? `Group type ${index + 1}` : "Default group type"}
                  custom={mode === "custom"} onUploading={uploadState}
                  onChange={(patch) => {
                    if (mode === "standard") setStandard((current) => ({ ...current, ...patch }))
                    else setCustom((current) => current.map((item) => item.id === type.id ? { ...item, ...patch } : item))
                  }}
                  onRemove={mode === "custom" && custom.length > 1 ? () => setCustom((current) => current.filter((item) => item.id !== type.id)) : undefined}
                  uploading={uploads > 0} />
              ))}
              {mode === "custom" && (
                <Button type="button" variant="outline" className="justify-self-start" disabled={custom.length >= 8}
                  onClick={() => {
                    const group = newGroup(nextGroupId.current++)
                    setCustom((current) => [...current, group])
                  }}><PlusIcon /> Add group type</Button>
              )}
            </>
          )}

          {step === 2 && (
            <>
              <p className="text-sm text-muted-foreground">These questions appear when people join. Their answers are visible to members of this community.</p>
              <QuestionEditor questions={profileQuestions} onChange={setProfileQuestions} limit={50} reorder />
            </>
          )}

          {step === profileStep && (
            <>
              <CommunityProfileFields name={profile.displayName} age={profile.ageRange} note={profile.note} />
              {profileQuestions.length > 0 && (
                <fieldset className="grid gap-4 rounded-lg border p-3">
                  <legend className="px-1 text-sm font-medium">Your answers</legend>
                  <QuestionFields profile answers={profileAnswers} questions={profileQuestions.map((draft) => {
                    const question = questionInput(draft)
                    return { id: draft.id, label: question.label, answer_type: question.answerType, options: question.options, is_required: question.required }
                  })} />
                </fieldset>
              )}
              <fieldset className="grid gap-4 rounded-lg border p-3 sm:grid-cols-2">
                <legend className="px-1 text-sm font-medium">Community colors</legend>
                <ColorField label="Background" value={backgroundColor} onChange={setBackgroundColor} />
                <ColorField label="Accent" value={accentColor} onChange={setAccentColor} />
              </fieldset>
            </>
          )}

          {step === reviewStep && (
            <>
              <div className="grid gap-3 rounded-xl border p-4" style={{ backgroundColor, color: communityTextColor(backgroundColor) }}>
                {bannerPath && <Banner path={bannerPath} />}
                <h3 className="font-heading text-2xl font-semibold">{name}</h3>
                <p className="text-sm">{categoryLabel(category, categoryDetail)} · {accessLabels[accessPolicy]}</p>
                <span className="h-1 w-14 rounded-full" style={{ backgroundColor: accentColor }} />
              </div>
              <ul className="divide-y rounded-lg border px-3">
                {types.map((type) => (
                  <li key={type.id} className="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1 py-3 text-sm">
                    <span className="font-medium">{type.icon} {type.name}</span>
                    <span className="text-muted-foreground">{type.min === type.max ? `Exactly ${type.max}` : `${type.min}–${type.max}`} members · {type.questions.length} {type.questions.length === 1 ? "question" : "questions"}</span>
                  </li>
                ))}
              </ul>
              {profileQuestions.length > 0 && (
                <p className="text-sm text-muted-foreground">{profileQuestions.length} community {profileQuestions.length === 1 ? "question" : "questions"}</p>
              )}
              <p className="text-sm text-muted-foreground">You’ll join as {profile.displayName}. Share the invitation from your community page after creating it.</p>
            </>
          )}
        </div>

        {error && <p className="mt-4 text-sm text-destructive" role="alert">{error}</p>}
        <div className="mt-6 flex flex-wrap items-center justify-between gap-2 border-t pt-4">
          {step > 0 ? (
            <Button type="button" variant="outline" disabled={uploads > 0 || saving} onClick={(event) => {
              if (step === profileStep && event.currentTarget.form) readProfile(event.currentTarget.form)
              goTo(step - 1)
            }}><ArrowLeftIcon /> Back</Button>
          ) : <span />}
          <Button type="submit" disabled={uploads > 0 || saving}>
            {saving ? "Creating…" : step === reviewStep ? "Create community" : "Continue"}
            {step < reviewStep && <ArrowRightIcon />}
          </Button>
        </div>
      </form>
    </div>
  )
}

function GroupTypeEditor({ type, title, custom, onChange, onRemove, onUploading, uploading }: {
  type: GroupDraft
  title: string
  custom: boolean
  onChange: (values: Partial<GroupDraft>) => void
  onRemove?: () => void
  onUploading: (uploading: boolean) => void
  uploading: boolean
}) {
  return (
    <fieldset className="grid gap-4 rounded-lg border p-3 sm:p-4">
      <legend className="px-1 text-sm font-medium">{title}</legend>
      <div className="flex items-end gap-2">
        <label className={`${fieldClass} flex-1`}>Group type name
          <Input value={type.name} required maxLength={40} onChange={(event) => onChange({ name: event.target.value })} />
        </label>
        {onRemove && <Button type="button" variant="ghost" size="icon" aria-label={`Remove ${title.toLowerCase()}`}
          disabled={uploading} onClick={onRemove}><XIcon /></Button>}
      </div>
      <div className="grid grid-cols-2 gap-4">
        <label className={fieldClass}>Minimum to be ready
          <Input type="number" min={1} max={100} required value={type.min || ""}
            onChange={(event) => onChange({ min: Number(event.target.value) })} />
        </label>
        <label className={fieldClass}>Maximum members
          <Input type="number" min={1} max={100} required value={type.max || ""}
            onChange={(event) => onChange({ max: Number(event.target.value) })} />
        </label>
      </div>
      {type.min > 0 && type.max >= type.min && (
        <p className="text-sm text-muted-foreground" role="status">
          {type.min === type.max
            ? `Groups are ready and full at exactly ${type.max} ${type.max === 1 ? "member" : "members"}.`
            : `Groups are ready at ${type.min} and full at ${type.max} members.`}
        </p>
      )}
      {custom && (
        <>
          <div className="grid gap-4 sm:grid-cols-2">
            <label className={fieldClass}>Group names
              <select className={selectClass} value={type.naming}
                onChange={(event) => onChange({ naming: event.target.value as GroupTypeInput["naming"] })}>
                <option value="numbered">Use group numbers</option>
                <option value="optional">Require a name</option>
              </select>
            </label>
            <label className={fieldClass}>Extra questions allowed
              <Input type="number" min={0} max={10} required value={type.extraQuestionLimit}
                onChange={(event) => onChange({ extraQuestionLimit: Number(event.target.value) })} />
            </label>
            <label className={fieldClass}>Group type icon
              <select className={selectClass} value={type.icon} onChange={(event) => onChange({ icon: event.target.value as GroupTypeInput["icon"] })}>
                {groupIcons.map((icon) => <option key={icon}>{icon}</option>)}
              </select>
            </label>
            <ColorField label="Group type color" value={type.color} onChange={(color) => onChange({ color })} />
          </div>
          <BannerInput label="Group type banner (optional)" path={type.bannerPath}
            onChange={(bannerPath) => onChange({ bannerPath })} onUploading={onUploading} />
          <div className="grid gap-2 border-t pt-4">
            <h3 className="text-sm font-semibold">Shared questions</h3>
            <p className="text-sm text-muted-foreground">People answer these when they create or join a group of this type.</p>
            <QuestionEditor questions={type.questions} limit={50} onChange={(questions) => onChange({ questions })} reorder />
          </div>
        </>
      )}
    </fieldset>
  )
}

function ColorField({ label, value, onChange }: { label: string; value: string; onChange: (color: string) => void }) {
  return (
    <label className={fieldClass}>{label}
      <span className="flex items-center gap-2">
        <input type="color" value={value} onChange={(event) => onChange(event.target.value)} className="h-8 w-12 cursor-pointer rounded-md border bg-background p-0.5" />
        <span className="font-mono text-xs uppercase text-muted-foreground">{value}</span>
      </span>
    </label>
  )
}
