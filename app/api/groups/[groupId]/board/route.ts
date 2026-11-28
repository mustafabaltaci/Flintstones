import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/database/server";
import { isSameOriginRequest } from "@/lib/same-origin-request";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

async function context(groupId: string) {
  const db = await createClient();
  const userId = db.user?.id;
  if (!userId) return { response: NextResponse.json({ error: "Sign in to open this board." }, { status: 401 }) } as const;

  const { data: group } = await db.from("community_groups").select("id,community_id,leader_member_id").eq("id", groupId).maybeSingle();
  if (!group) return { response: NextResponse.json({ error: "Board not found." }, { status: 404 }) } as const;
  const { data: boardWorkspace } = await db.from("community_group_workspaces").select("id").eq("group_id", groupId).eq("workspace_type", "board").is("archived_at", null).maybeSingle();
  if (!boardWorkspace) return { response: NextResponse.json({ error: "This group has not added a board." }, { status: 404 }) } as const;
  const { data: membership } = await db.rpc("get_my_community_membership", { p_community_id: group.community_id });
  const me = (membership ?? [])[0] as { member_id: string; group_id: string | null } | undefined;
  if (!me) return { response: NextResponse.json({ error: "Only this group's members can access its board." }, { status: 403 }) } as const;
  const { data: meRow } = await db.from("community_members").select("role").eq("id", me.member_id).maybeSingle();
  const isManager = meRow?.role === "manager" || meRow?.role === "owner";
  if (!isManager && me.group_id !== groupId) return { response: NextResponse.json({ error: "Only this group's members can access its board." }, { status: 403 }) } as const;
  return { db, group, memberId: me.member_id, isLeader: me.member_id === group.leader_member_id || isManager } as const;
}

export async function POST(request: NextRequest, { params }: { params: Promise<{ groupId: string }> }) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 });
  const { groupId } = await params;
  if (!uuid.test(groupId)) return NextResponse.json({ error: "Board not found." }, { status: 404 });
  if (Number(request.headers.get("content-length") || 0) > 16 * 1024) return NextResponse.json({ error: "The board update is too large." }, { status: 413 });
  const ctx = await context(groupId);
  if ("response" in ctx) return ctx.response;
  let body: Record<string, unknown>;
  try { body = await request.json(); } catch { return NextResponse.json({ error: "The board update could not be read." }, { status: 400 }); }

  const action = body.action;
  if (action === "create-list") {
    const name = typeof body.name === "string" ? body.name.trim() : "";
    if (!ctx.isLeader) return NextResponse.json({ error: "Only the group leader can manage lists." }, { status: 403 });
    if (!name || name.length > 50) return NextResponse.json({ error: "List names must be 1–50 characters." }, { status: 422 });
    const { data: last } = await ctx.db.from("community_group_board_lists").select("sort_order").eq("group_id", groupId).order("sort_order", { ascending: false }).limit(1).maybeSingle();
    const { data, error } = await ctx.db.from("community_group_board_lists").insert({ group_id: groupId, name, sort_order: (last?.sort_order ?? -1) + 1 }).select("id,name,kind,sort_order").single();
    if (error) return NextResponse.json({ error: "We couldn't add that list." }, { status: 422 });
    return NextResponse.json({ list: data }, { status: 201 });
  }

  if (action === "create-card") {
    const title = typeof body.title === "string" ? body.title.trim() : "";
    const listId = typeof body.listId === "string" ? body.listId : "";
    if (!uuid.test(listId) || !title || title.length > 120) return NextResponse.json({ error: "Add a title of up to 120 characters." }, { status: 422 });
    const { data: list } = await ctx.db.from("community_group_board_lists").select("id").eq("id", listId).eq("group_id", groupId).maybeSingle();
    if (!list) return NextResponse.json({ error: "Choose a list on this board." }, { status: 422 });
    const { data: last } = await ctx.db.from("community_group_board_cards").select("sort_order").eq("list_id", listId).order("sort_order", { ascending: false }).limit(1).maybeSingle();
    const { data, error } = await ctx.db.from("community_group_board_cards").insert({ group_id: groupId, list_id: listId, title, created_by_member_id: ctx.memberId, sort_order: (last?.sort_order ?? -1) + 1 }).select("id,group_id,list_id,title,description,assignee_member_id,due_date,sort_order,created_by_member_id,created_at,updated_at").single();
    if (error) return NextResponse.json({ error: "We couldn't create that card." }, { status: 422 });
    return NextResponse.json({ card: data }, { status: 201 });
  }

  if (action === "comment") {
    const cardId = typeof body.cardId === "string" ? body.cardId : "";
    const text = typeof body.body === "string" ? body.body.trim() : "";
    if (!uuid.test(cardId) || !text || text.length > 2000) return NextResponse.json({ error: "Write a comment of up to 2,000 characters." }, { status: 422 });
    const { data, error } = await ctx.db.from("community_group_board_comments").insert({ group_id: groupId, card_id: cardId, author_member_id: ctx.memberId, body: text }).select("id,card_id,author_member_id,body,created_at").single();
    if (error) return NextResponse.json({ error: "We couldn't add the comment." }, { status: 422 });
    return NextResponse.json({ comment: data }, { status: 201 });
  }

  if (action === "checklist") {
    const cardId = typeof body.cardId === "string" ? body.cardId : "";
    const title = typeof body.title === "string" ? body.title.trim() : "";
    if (!uuid.test(cardId) || !title || title.length > 80) return NextResponse.json({ error: "Add a checklist title of up to 80 characters." }, { status: 422 });
    const { data: last } = await ctx.db.from("community_group_board_checklists").select("sort_order").eq("card_id", cardId).order("sort_order", { ascending: false }).limit(1).maybeSingle();
    const { data, error } = await ctx.db.from("community_group_board_checklists").insert({ group_id: groupId, card_id: cardId, title, sort_order: (last?.sort_order ?? -1) + 1 }).select("id,card_id,title,sort_order").single();
    if (error) return NextResponse.json({ error: "We couldn't add that checklist." }, { status: 422 });
    return NextResponse.json({ checklist: data }, { status: 201 });
  }

  if (action === "checklist-item") {
    const checklistId = typeof body.checklistId === "string" ? body.checklistId : "";
    const title = typeof body.title === "string" ? body.title.trim() : "";
    if (!uuid.test(checklistId) || !title || title.length > 160) return NextResponse.json({ error: "Add an item of up to 160 characters." }, { status: 422 });
    const { data: last } = await ctx.db.from("community_group_board_checklist_items").select("sort_order").eq("checklist_id", checklistId).order("sort_order", { ascending: false }).limit(1).maybeSingle();
    const { data, error } = await ctx.db.from("community_group_board_checklist_items").insert({ group_id: groupId, checklist_id: checklistId, title, sort_order: (last?.sort_order ?? -1) + 1 }).select("id,checklist_id,title,is_complete,sort_order").single();
    if (error) return NextResponse.json({ error: "We couldn't add that checklist item." }, { status: 422 });
    return NextResponse.json({ item: data }, { status: 201 });
  }
  return NextResponse.json({ error: "Unknown board action." }, { status: 422 });
}

export async function PATCH(request: NextRequest, { params }: { params: Promise<{ groupId: string }> }) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 });
  const { groupId } = await params;
  if (!uuid.test(groupId)) return NextResponse.json({ error: "Board not found." }, { status: 404 });
  let body: Record<string, unknown>;
  try { body = await request.json(); } catch { return NextResponse.json({ error: "The board update could not be read." }, { status: 400 }); }

  if (body.action === "move-card") {
    const cardId = typeof body.cardId === "string" ? body.cardId : "";
    const listId = typeof body.listId === "string" ? body.listId : "";
    if (!uuid.test(cardId) || !uuid.test(listId)) return NextResponse.json({ error: "Choose a valid card and list." }, { status: 422 });
    const db = await createClient();
    const { error } = await db.rpc("move_community_group_board_card", { p_group_id: groupId, p_card_id: cardId, p_list_id: listId });
    if (error) return NextResponse.json({ error: "We couldn't move that card." }, { status: error.code === "42501" ? 403 : 422 });
    return NextResponse.json({ ok: true });
  }

  const ctx = await context(groupId);
  if ("response" in ctx) return ctx.response;

  if (body.action === "reorder-lists") {
    if (!ctx.isLeader) return NextResponse.json({ error: "Only the group leader can manage lists." }, { status: 403 });
    const listIds = Array.isArray(body.listIds) ? body.listIds.filter((id): id is string => typeof id === "string") : [];
    if (listIds.length > 30 || listIds.some(id => !uuid.test(id))) return NextResponse.json({ error: "Choose valid lists on this board." }, { status: 422 });
    const { error } = await ctx.db.rpc("reorder_community_group_board_lists", { p_group_id: groupId, p_list_ids: listIds });
    if (error) return NextResponse.json({ error: "We couldn't reorder the lists." }, { status: error.code === "42501" ? 403 : 422 });
    return NextResponse.json({ ok: true });
  }

  if (body.action === "rename-list") {
    const listId = typeof body.listId === "string" ? body.listId : "";
    const name = typeof body.name === "string" ? body.name.trim() : "";
    if (!ctx.isLeader) return NextResponse.json({ error: "Only the group leader can manage lists." }, { status: 403 });
    if (!uuid.test(listId) || !name || name.length > 50) return NextResponse.json({ error: "List names must be 1–50 characters." }, { status: 422 });
    const { error } = await ctx.db.from("community_group_board_lists").update({ name }).eq("id", listId).eq("group_id", groupId);
    if (error) return NextResponse.json({ error: "We couldn't rename that list." }, { status: 422 });
    return NextResponse.json({ ok: true });
  }

  if (body.action === "update-card") {
    const cardId = typeof body.cardId === "string" ? body.cardId : "";
    const title = typeof body.title === "string" ? body.title.trim() : "";
    const description = typeof body.description === "string" ? body.description.trim() : "";
    const dueDate = body.dueDate === null || body.dueDate === "" ? null : typeof body.dueDate === "string" && /^\d{4}-\d{2}-\d{2}$/.test(body.dueDate) ? body.dueDate : undefined;
    const assignee = body.assigneeMemberId === null || body.assigneeMemberId === "" ? null : typeof body.assigneeMemberId === "string" && uuid.test(body.assigneeMemberId) ? body.assigneeMemberId : undefined;
    if (!uuid.test(cardId) || !title || title.length > 120 || description.length > 4000 || dueDate === undefined || assignee === undefined) return NextResponse.json({ error: "Check the card details and try again." }, { status: 422 });
    if (assignee) {
      const { data: member } = await ctx.db.from("community_members").select("id").eq("id", assignee).eq("group_id", groupId).maybeSingle();
      if (!member) return NextResponse.json({ error: "Choose a member of this group." }, { status: 422 });
    }
    const { error } = await ctx.db.from("community_group_board_cards").update({ title, description, due_date: dueDate, assignee_member_id: assignee, updated_at: new Date().toISOString() }).eq("id", cardId).eq("group_id", groupId);
    if (error) return NextResponse.json({ error: "We couldn't save the card." }, { status: 422 });
    return NextResponse.json({ ok: true });
  }
  if (body.action === "toggle-checklist-item") {
    const itemId = typeof body.itemId === "string" ? body.itemId : "";
    if (!uuid.test(itemId) || typeof body.isComplete !== "boolean") return NextResponse.json({ error: "Choose a valid checklist item." }, { status: 422 });
    const { error } = await ctx.db.from("community_group_board_checklist_items").update({ is_complete: body.isComplete }).eq("id", itemId).eq("group_id", groupId);
    if (error) return NextResponse.json({ error: "We couldn't update that checklist item." }, { status: 422 });
    return NextResponse.json({ ok: true });
  }
  return NextResponse.json({ error: "Unknown board action." }, { status: 422 });
}

export async function DELETE(request: NextRequest, { params }: { params: Promise<{ groupId: string }> }) {
  if (!isSameOriginRequest(request)) return NextResponse.json({ error: "Invalid request origin." }, { status: 403 });
  const { groupId } = await params;
  if (!uuid.test(groupId)) return NextResponse.json({ error: "Board not found." }, { status: 404 });
  const ctx = await context(groupId);
  if ("response" in ctx) return ctx.response;
  const kind = request.nextUrl.searchParams.get("kind");
  const id = request.nextUrl.searchParams.get("id") ?? "";
  if (!uuid.test(id)) return NextResponse.json({ error: "Choose a valid item." }, { status: 422 });
  if (kind === "card") {
    const { error } = await ctx.db.from("community_group_board_cards").delete().eq("id", id).eq("group_id", groupId);
    if (error) return NextResponse.json({ error: "We couldn't delete that card." }, { status: 422 });
    return NextResponse.json({ ok: true });
  }
  if (kind === "list") {
    if (!ctx.isLeader) return NextResponse.json({ error: "Only the group leader can manage lists." }, { status: 403 });
    const { data: list } = await ctx.db.from("community_group_board_lists").select("id,kind").eq("id", id).eq("group_id", groupId).maybeSingle();
    if (!list || list.kind !== null) return NextResponse.json({ error: "Default lists cannot be removed." }, { status: 422 });
    const { count } = await ctx.db.from("community_group_board_cards").select("id", { count: "exact", head: true }).eq("list_id", id);
    if (count) return NextResponse.json({ error: "Move or delete this list's cards first." }, { status: 409 });
    const { error } = await ctx.db.from("community_group_board_lists").delete().eq("id", id).eq("group_id", groupId);
    if (error) return NextResponse.json({ error: "We couldn't delete that list." }, { status: 422 });
    return NextResponse.json({ ok: true });
  }
  return NextResponse.json({ error: "Unknown board item." }, { status: 422 });
}

