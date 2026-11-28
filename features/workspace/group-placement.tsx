"use client"

import Link from "next/link"
import { useRouter } from "next/navigation"
import { useState, type FormEvent } from "react"

import { Button } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { newGroupKey, suggestPlacement, type PlacementDraft, type PlacementOptions, type PlacementResult } from "@/lib/group-placement"
import { fieldClass, selectClass } from "./admission-fields"

export function GroupPlacement({ communityId }: { communityId: string }) {
  const router = useRouter()
  const endpoint = `/api/communities/${communityId}/placement`
  const [options, setOptions] = useState<PlacementOptions>()
  const [draft, setDraft] = useState<PlacementDraft>()
  const [typeId, setTypeId] = useState("")
  const [pending, setPending] = useState<"prepare" | "apply">()
  const [result, setResult] = useState<PlacementResult>()
  const [error, setError] = useState("")

  const selectedType = options?.types.find((type) => type.id === typeId)
  const memberNames = new Map(options?.members.map(({ id, name }) => [id, name]))
  const assignments = new Map<string, string[]>()
  for (const { id } of options?.members ?? []) {
    const destination = draft?.destinations[id]
    if (!destination) continue
    const members = assignments.get(destination) ?? []
    members.push(id)
    assignments.set(destination, members)
  }

  const existing = options?.groups.map((group) => ({ ...group, memberIds: assignments.get(group.id) ?? [] })) ?? []
  const newGroups = draft?.newGroups.map((group, index) => {
    const key = newGroupKey(index)
    const memberIds = assignments.get(key) ?? []
    const leaderId = group.leaderId && memberIds.includes(group.leaderId) ? group.leaderId : memberIds[0]
    const name = group.name.trim()
    const valid = memberIds.length === 0 || (
      memberIds.length >= group.type.min && memberIds.length <= group.type.max && (!group.type.requiresName || name.length > 0)
    )

    return { ...group, key, name, memberIds, leaderId, valid, label: name || `${group.type.name} (new ${index + 1})` }
  }) ?? []
  const placed = [...assignments.values()].reduce((total, members) => total + members.length, 0)
  const canApply = placed > 0 && existing.every((group) => group.memberIds.length <= group.seats) && newGroups.every((group) => group.valid)

  async function prepare() {
    setPending("prepare")
    setError("")
    setResult(undefined)
    try {
      const response = await fetch(endpoint, { cache: "no-store" })
      if (!response.ok) {
        const { error } = await response.json() as { error: string }
        setError(error)
        return
      }
      const data = await response.json() as PlacementOptions
      const defaultType = data.types.find((type) => !type.requiresName) ?? data.types[0]
      setOptions(data)
      setTypeId(defaultType?.id ?? "")
      setDraft(suggestPlacement(data, defaultType))
    } catch {
      setError("Could not load the placement proposal. Try again.")
    } finally {
      setPending(undefined)
    }
  }

  async function apply(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!canApply || pending) return
    setPending("apply")
    setError("")
    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          existing: existing.filter(({ memberIds }) => memberIds.length > 0)
            .map(({ id, memberIds }) => ({ groupId: id, memberIds })),
          newGroups: newGroups.filter(({ memberIds }) => memberIds.length > 0)
            .map(({ type, name, leaderId, memberIds }) => ({ groupTypeId: type.id, name, leaderId, memberIds })),
        }),
      })
      if (!response.ok) {
        const { error } = await response.json() as { error: string }
        setError(error)
        if (response.status === 409) setDraft(undefined)
        return
      }
      setResult(await response.json() as PlacementResult)
      setDraft(undefined)
      router.refresh()
    } catch {
      setDraft(undefined)
      setError("Could not confirm the result. Prepare a new proposal before retrying.")
    } finally {
      setPending(undefined)
    }
  }

  function editGroup(index: number, change: { name: string } | { leaderId: string }) {
    setDraft((current) => current && ({
      ...current,
      newGroups: current.newGroups.map((group, position) => position === index ? { ...group, ...change } : group),
    }))
  }

  return (
    <section aria-labelledby="group-placement" className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
      <h2 id="group-placement" className="font-heading text-lg font-semibold">Group placement</h2>
      <p className="text-sm text-muted-foreground">Fill open groups first, then propose new groups. Members with a recorded adult age range and no pending group request or invitation can be placed in groups without required questions.</p>
      <Button type="button" variant="outline" className="justify-self-start" disabled={!!pending} onClick={prepare}>
        {pending === "prepare" ? "Preparing…" : draft ? "Refresh proposal" : "Prepare proposal"}
      </Button>
      {draft && options && (
        <form onSubmit={apply} aria-busy={pending === "apply"} className="grid gap-4">
          {options.types.length > 0 && options.members.length > 0 && (
            <div className="grid gap-2">
              <label className={fieldClass}>Group type for new groups
                <select className={selectClass} value={typeId} disabled={!!pending} onChange={(event) => setTypeId(event.target.value)}>
                  {options.types.map((type) => <option key={type.id} value={type.id}>{type.name}</option>)}
                </select>
              </label>
              <div className="flex flex-wrap gap-2">
                <Button type="button" variant="outline" size="sm" disabled={!!pending} onClick={() => setDraft(suggestPlacement(options, selectedType))}>Rebuild proposal</Button>
                <Button type="button" variant="outline" size="sm" disabled={!!pending || !selectedType} onClick={() => {
                  if (selectedType) setDraft({ ...draft, newGroups: [...draft.newGroups, { type: selectedType, name: "" }] })
                }}>Add group</Button>
              </div>
            </div>
          )}
          {options.members.length > 0 ? (
            <>
              <p className="text-sm text-muted-foreground" role="status">{placed} of {options.members.length} eligible members placed in the proposal.</p>
              <ul className="max-h-72 divide-y overflow-y-auto rounded-md border px-3">
                {options.members.map((member) => (
                  <li key={member.id} className="py-2">
                    <label className={fieldClass}>
                      <span className="wrap-anywhere">{member.name}</span>
                      <select className={selectClass} disabled={!!pending} value={draft.destinations[member.id] ?? ""}
                        onChange={(event) => setDraft({ ...draft, destinations: { ...draft.destinations, [member.id]: event.target.value } })}>
                        <option value="">Leave unplaced</option>
                        {existing.map((group) => <option key={group.id} value={group.id}>{group.name} · {group.memberIds.length}/{group.seats} seats selected</option>)}
                        {newGroups.map((group) => <option key={group.key} value={group.key}>{group.label} · {group.memberIds.length}/{group.type.max}</option>)}
                      </select>
                    </label>
                  </li>
                ))}
              </ul>
            </>
          ) : <p className="text-sm text-muted-foreground">No eligible ungrouped members.</p>}
          {existing.some((group) => group.memberIds.length > group.seats) && (
            <p className="text-sm text-destructive" role="alert">Reduce the proposed membership of groups that exceed their available seats.</p>
          )}
          {options.members.length > 0 && existing.length === 0 && options.types.length === 0 && (
            <p className="text-sm text-muted-foreground">No open group with available seats or group type is eligible for placement.</p>
          )}
          {newGroups.map((group, index) => (
            <fieldset key={group.key} className="grid min-w-0 gap-2 rounded-md border p-3" disabled={!!pending}>
              <legend className="px-1 text-sm font-medium">{group.label}</legend>
              <p className="text-sm text-muted-foreground">{group.memberIds.length} members selected. Capacity {group.type.min}–{group.type.max}.</p>
              {group.type.requiresName && (
                <label className={fieldClass}>Group name
                  <Input maxLength={60} value={draft.newGroups[index].name} onChange={(event) => editGroup(index, { name: event.target.value })} />
                </label>
              )}
              {group.leaderId && (
                <label className={fieldClass}>Group leader
                  <select className={selectClass} value={group.leaderId} onChange={(event) => editGroup(index, { leaderId: event.target.value })}>
                    {group.memberIds.map((id) => <option key={id} value={id}>{memberNames.get(id)}</option>)}
                  </select>
                </label>
              )}
              {!group.valid && <p className="text-sm text-destructive">Check the group size and required name.</p>}
            </fieldset>
          ))}
          <Button type="submit" className="justify-self-start" disabled={!canApply || !!pending}>
            {pending === "apply" ? "Applying…" : "Apply placement"}
          </Button>
        </form>
      )}
      {error && <p className="text-sm text-destructive" role="alert">{error}</p>}
      {result && (
        <div role="status" className="grid gap-2 text-sm">
          <p>Placed {result.memberCount} {result.memberCount === 1 ? "member" : "members"}. Created {result.newGroupIds.length} {result.newGroupIds.length === 1 ? "group" : "groups"}.</p>
          {result.newGroupIds.length > 0 && (
            <ul className="flex flex-wrap gap-2">
              {result.newGroupIds.map((id, index) => (
                <li key={id}><Link href={`/groups/${id}`} className="text-primary underline underline-offset-4">Open new group {index + 1}</Link></li>
              ))}
            </ul>
          )}
        </div>
      )}
    </section>
  )
}
