export type PlacementType = { id: string; name: string; min: number; max: number; requiresName: boolean }
export type PlacementOptions = {
  members: { id: string; name: string }[]
  groups: { id: string; name: string; seats: number }[]
  types: PlacementType[]
}
export type PlacementDraft = {
  destinations: Record<string, string>
  newGroups: { type: PlacementType; name: string; leaderId?: string }[]
}
export type PlacementResult = { memberCount: number; newGroupIds: string[] }

export function suggestPlacement(options: PlacementOptions, type?: PlacementType): PlacementDraft {
  const destinations: PlacementDraft["destinations"] = {}
  const newGroups: PlacementDraft["newGroups"] = []
  let nextMember = 0

  function allocate(destination: string, seats: number) {
    for (const member of options.members.slice(nextMember, nextMember + seats)) {
      destinations[member.id] = destination
    }
    nextMember = Math.min(nextMember + seats, options.members.length)
  }

  for (const group of options.groups) allocate(group.id, group.seats)
  if (!type) return { destinations, newGroups }

  const remaining = options.members.length - nextMember
  const groupsForEveryone = Math.ceil(remaining / type.max)
  const canPlaceEveryone = remaining >= groupsForEveryone * type.min
  const count = canPlaceEveryone ? groupsForEveryone : Math.floor(remaining / type.max)
  const peopleToPlace = canPlaceEveryone ? remaining : count * type.max
  for (let index = 0; index < count; index++) {
    const size = Math.floor(peopleToPlace / count) + Number(index < peopleToPlace % count)
    newGroups.push({ type, name: "" })
    allocate(newGroupKey(index), size)
  }

  return { destinations, newGroups }
}

export function newGroupKey(index: number) {
  return `new-${index}`
}
