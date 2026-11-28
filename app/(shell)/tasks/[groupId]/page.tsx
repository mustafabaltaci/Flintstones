import Link from "next/link"
import { notFound, redirect } from "next/navigation"

import { buttonVariants } from "@/components/ui/button"
import { GroupBoard, type BoardCard, type BoardChecklist, type BoardComment, type BoardItem, type BoardList, type BoardMember } from "@/features/workspace/board/group-board"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { createClient } from "@/lib/database/server"
import { communityMembership, groupTitle, records, UUID, type Group } from "@/lib/database/workspace"

function groupRows<T>(rows: T[], key: (row: T) => string) {
  const groups = new Map<string, T[]>()
  for (const row of rows) {
    const id = key(row)
    const group = groups.get(id)
    if (group) group.push(row)
    else groups.set(id, [row])
  }
  return groups
}

export default async function Page({ params }: PageProps<"/tasks/[groupId]">) {
  const { groupId } = await params
  if (!UUID.test(groupId)) notFound()
  const db = await createClient()
  const group = records(await db.from("community_groups").select("id,community_id,name,group_number,group_type_id,leader_member_id")
    .eq("id", groupId).maybeSingle().overrideTypes<Pick<Group, "id" | "community_id" | "name" | "group_number" | "group_type_id" | "leader_member_id">>())
  if (!group) notFound()
  const [membership, managerResult, boardResult] = await Promise.all([
    communityMembership(db, group.community_id),
    db.rpc("can_manage_community_group_workspace", { p_group_id: groupId }).overrideTypes<boolean, { merge: false }>(),
    db.from("community_group_workspaces").select("id").eq("group_id", groupId).eq("workspace_type", "board").is("archived_at", null).maybeSingle(),
  ])
  const manager = records(managerResult) === true
  if (!manager && membership?.group_id !== groupId) notFound()
  if (!records(boardResult)) redirect(`/groups/${groupId}`)

  const [type, members, lists, cards, comments, checklists, items] = await Promise.all([
    db.from("community_group_types").select("name").eq("id", group.group_type_id).maybeSingle(),
    db.from("community_members").select("id,display_name").eq("group_id", groupId).order("created_at").overrideTypes<BoardMember[]>(),
    db.from("community_group_board_lists").select("id,name,kind,sort_order").eq("group_id", groupId).order("sort_order").overrideTypes<BoardList[]>(),
    db.from("community_group_board_cards").select("id,group_id,list_id,title,description,assignee_member_id,due_date,sort_order,created_by_member_id,created_at,updated_at").eq("group_id", groupId).order("sort_order")
      .overrideTypes<Omit<BoardCard, "comments" | "checklists">[]>(),
    db.from("community_group_board_comments").select("id,card_id,author_member_id,body,created_at").eq("group_id", groupId).order("created_at").overrideTypes<BoardComment[]>(),
    db.from("community_group_board_checklists").select("id,card_id,title,sort_order").eq("group_id", groupId).order("sort_order").overrideTypes<Omit<BoardChecklist, "items">[]>(),
    db.from("community_group_board_checklist_items").select("id,checklist_id,title,is_complete,sort_order").eq("group_id", groupId).order("sort_order").overrideTypes<BoardItem[]>(),
  ])
  const commentsByCard = groupRows(records(comments) ?? [], (comment) => comment.card_id)
  const checklistsByCard = groupRows(records(checklists) ?? [], (checklist) => checklist.card_id)
  const itemsByChecklist = groupRows(records(items) ?? [], (item) => item.checklist_id)
  const boardCards = (records(cards) ?? []).map((card) => ({
    ...card,
    comments: commentsByCard.get(card.id) ?? [],
    checklists: (checklistsByCard.get(card.id) ?? []).map((checklist) => ({ ...checklist, items: itemsByChecklist.get(checklist.id) ?? [] })),
  }))

  return (
    <>
      <PageHeader title={groupTitle(group, records(type)?.name)} description="Task board"
        actions={<Link href={`/groups/${group.id}`} className={buttonVariants({ variant: "outline" })}>Back to group</Link>}
      />
      <GroupBoard groupId={group.id} lists={records(lists) ?? []} cards={boardCards}
        members={records(members) ?? []} isLeader={manager || membership?.member_id === group.leader_member_id} locale="en"
      />
    </>
  )
}
