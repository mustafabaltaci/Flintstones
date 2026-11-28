import type { PostgrestError } from "@supabase/postgrest-js"

import type { AccessPolicy } from "../community-input"
import type { DatabaseClient } from "./server"

export { UUID } from "../form-answers"

export const categories = {
  education: "Education",
  software_technology: "Software & technology",
  sports: "Sports",
  games_esports: "Games & esports",
  nature: "Nature & outdoors",
  arts_music: "Arts & music",
  work_careers: "Work & careers",
  volunteering: "Volunteering",
  events: "Events",
  other: "Other",
} as const

export function categoryLabel(category: string, detail: string | null) {
  return category === "other" && detail
    ? detail
    : (categories[category as keyof typeof categories] ?? "Community")
}

export type Community = {
  id: string
  name: string
  category: string
  category_detail: string | null
  owner_id: string
}

export type Group = {
  id: string
  community_id: string
  name: string | null
  group_number: number
  group_type_id: string
  leader_member_id: string
  is_open: boolean
  join_policy: AccessPolicy
}

export function groupTitle(group: Pick<Group, "name" | "group_number">, typeName = "Group") {
  return group.name || `${typeName} ${group.group_number}`
}

type Membership = { member_id: string; group_id: string | null }


export function records<T>(result: { data: T | null; error: PostgrestError | null }) {
  if (result.error) {
    console.error("Could not load Birarada records", { code: result.error.code })
    throw new Error("Could not load Birarada records.")
  }
  return result.data
}

export async function myCommunities(db: DatabaseClient) {
  const ids = (records(await db.rpc("get_my_community_ids")) as string[] | null) ?? []
  if (!ids.length) return []
  return records(await db.from("communities").select("id,name,category,category_detail,owner_id")
    .in("id", ids).order("name").overrideTypes<Community[]>()) ?? []
}

export async function communityMembership(db: DatabaseClient, communityId: string) {
  const result = await db.rpc("get_my_community_membership", { p_community_id: communityId })
  return (records(result) as Membership[] | null)?.[0] ?? null
}

export async function accessibleBoards(db: DatabaseClient, communities: Community[]) {
  if (!communities.length) return []
  const boards = records(await db.from("community_group_workspaces")
    .select("group:community_groups!inner(id,community_id,name,group_number,group_type_id,leader_member_id,is_open,join_policy)")
    .eq("workspace_type", "board").is("archived_at", null)
    .in("group.community_id", communities.map((community) => community.id))
    .overrideTypes<{ group: Group }[], { merge: false }>()) ?? []
  return boards.map(({ group }) => group)
}

