import { Input } from "@/components/ui/input"
import { Textarea } from "@/components/ui/textarea"
import { accessLabels, accessPolicies, ageRanges, type AccessPolicy } from "@/lib/community-input"

export const selectClass = "h-9 w-full rounded-lg border border-input bg-background px-2.5 text-sm focus-visible:outline-2 focus-visible:outline-ring"
export const fieldClass = "grid gap-2 text-sm font-medium"

export function AdmissionSelect({ value, onChange }: { value?: AccessPolicy; onChange?: (value: AccessPolicy) => void }) {
  return (
    <select className={selectClass} name="joinPolicy" value={onChange ? value : undefined}
      defaultValue={onChange ? undefined : value ?? "open"}
      onChange={onChange ? (event) => onChange(event.target.value as AccessPolicy) : undefined}>
      {accessPolicies.map((policy) => <option key={policy} value={policy}>{accessLabels[policy]}</option>)}
    </select>
  )
}

export function CommunityProfileFields({ name = "", age = "", note = "" }: { name?: string; age?: string; note?: string }) {
  return (
    <div className="grid w-full gap-4">
      <label className={fieldClass}>Display name<Input name="displayName" defaultValue={name} maxLength={60} required /></label>
      <label className={fieldClass}>Age range <span className="font-normal text-muted-foreground">Optional</span>
        <select name="ageRange" defaultValue={age} className={selectClass}>
          <option value="">Prefer not to say</option>
          {Object.entries(ageRanges).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
        </select>
      </label>
      <label className={fieldClass}>Community note <span className="font-normal text-muted-foreground">Optional</span>
        <Textarea name="note" defaultValue={note} maxLength={160} rows={2} />
      </label>
      <p className="text-sm text-muted-foreground">Your community profile is visible to its members. Your account email stays private.</p>
    </div>
  )
}

