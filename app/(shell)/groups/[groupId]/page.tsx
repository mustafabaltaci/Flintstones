import Link from "next/link"
import { notFound } from "next/navigation"

import { Badge } from "@/components/ui/badge"
import { buttonVariants } from "@/components/ui/button"
import { AdmissionSelect, fieldClass, selectClass } from "@/features/workspace/admission-fields"
import { ConfirmRecordAction } from "@/features/workspace/confirm-record-action"
import { InviteQr } from "@/features/workspace/invite-qr"
import { InviteLink } from "@/features/workspace/invite-link"
import { MembershipAction } from "@/features/workspace/membership-action"
import { QuestionAnswers } from "@/features/workspace/question-answers"
import { QuestionFields, type Question } from "@/features/workspace/question-fields"
import { RecordForm } from "@/features/workspace/record-form"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { accessLabels } from "@/lib/community-input"
import type { FormAnswer } from "@/lib/form-answers"
import { createClient } from "@/lib/database/server"
import { communityMembership, groupTitle, records, UUID, type Group } from "@/lib/database/workspace"

type JoinRequest = { id: string; answers: FormAnswer[]; member: { display_name: string } | null }
type SharedQuestion = Question & { is_active: boolean }
type RequestStatus = { status: "pending" | "approved" | "rejected" | "cancelled" }
type InviteTarget = { id: string; display_name: string }

export default async function Page({ params }: PageProps<"/groups/[groupId]">) {
  const { groupId } = await params
  if (!UUID.test(groupId)) notFound()
  const db = await createClient()
  const group = records(await db.from("community_groups")
    .select("id,community_id,name,group_number,group_type_id,leader_member_id,is_open,join_policy")
    .eq("id", groupId).maybeSingle().overrideTypes<Group>())
  if (!group) notFound()
  const membership = await communityMembership(db, group.community_id)
  if (!membership) notFound()

  const [communityResult, typeResult, membersResult, managerResult, boardResult, statusResult, myInvitationResult] = await Promise.all([
    db.from("communities").select("name").eq("id", group.community_id).single(),
    db.from("community_group_types").select("name,max_members,valid_from").eq("id", group.group_type_id).single(),
    db.from("community_members").select("id,display_name").eq("group_id", groupId).order("created_at"),
    db.rpc("can_manage_community_group_workspace", { p_group_id: groupId }).overrideTypes<boolean, { merge: false }>(),
    db.from("community_group_workspaces").select("id").eq("group_id", groupId).eq("workspace_type", "board").is("archived_at", null).maybeSingle(),
    db.from("community_group_join_requests").select("status").eq("group_id", groupId).eq("member_id", membership.member_id)
      .maybeSingle().overrideTypes<RequestStatus>(),
    !membership.group_id ? db.from("community_group_invitations").select("id")
      .eq("group_id", groupId).eq("member_id", membership.member_id).eq("status", "pending").maybeSingle() : null,
  ])
  const community = records(communityResult)
  const type = records(typeResult)
  if (!type) notFound()
  const members = records(membersResult) ?? []
  const manager = records(managerResult) === true
  const board = records(boardResult)
  const status = records(statusResult)?.status
  const myInvitation = myInvitationResult ? records(myInvitationResult) : null
  const isLeader = membership.member_id === group.leader_member_id
  const canManageGroup = manager || isLeader
  const canUseBoard = manager || membership.group_id === groupId
  const full = members.length >= type.max_members
  const canJoin = !myInvitation && !membership.group_id && !isLeader && group.is_open && !full && group.join_policy !== "invite" && status !== "pending"
  const canInvite = isLeader && group.is_open && !full

  const typeQuestionsQuery = db.from("community_questions").select("id,label,answer_type,options,is_required,is_active")
    .eq("group_type_id", group.group_type_id).eq("audience", "shared").order("sort_order")
  const [typeQuestionsResult, extraQuestionsResult, inviteResult, requestsResult, candidatesResult, pendingInvitesResult] = await Promise.all([
    (canManageGroup ? typeQuestionsQuery : typeQuestionsQuery.eq("is_active", true)).overrideTypes<SharedQuestion[], { merge: false }>(),
    db.from("community_group_questions").select("id,label,answer_type,options,is_required")
      .eq("group_id", groupId).order("sort_order").overrideTypes<Question[], { merge: false }>(),
    canManageGroup && group.join_policy === "invite" ? db.rpc("get_my_group_invite_token", { p_group_id: groupId }) : null,
    canManageGroup ? db.from("community_group_join_requests")
      .select("id,answers,member:community_members!community_group_join_requests_member_id_fkey(display_name)")
      .eq("group_id", groupId).eq("status", "pending").order("created_at").overrideTypes<JoinRequest[], { merge: false }>() : null,
    canInvite ? db.from("community_members").select("id,display_name").eq("community_id", group.community_id)
      .is("group_id", null).neq("id", membership.member_id).order("display_name").order("id").overrideTypes<InviteTarget[]>() : null,
    isLeader ? db.from("community_group_invitations").select("member_id").eq("group_id", groupId).eq("status", "pending") : null,
  ])

  const typeQuestions = records(typeQuestionsResult) ?? []
  const extraQuestions = records(extraQuestionsResult) ?? []
  const questions = [...typeQuestions.filter((question) => question.is_active), ...extraQuestions]
  const questionsById = new Map([...typeQuestions, ...extraQuestions].map(({ id, label }) => [id, label]))
  const invite = inviteResult ? records(inviteResult) as string | null : null
  const inviteUrl = invite ? new URL(`/g/${invite}`, process.env.APP_URL).href : null
  const requests = requestsResult ? records(requestsResult) ?? [] : []
  const accessEndpoint = `/api/groups/${groupId}/access`
  const pendingInviteIds = new Set((pendingInvitesResult ? records(pendingInvitesResult) ?? [] : []).map(({ member_id }) => member_id))
  const inviteCandidates = (candidatesResult ? records(candidatesResult) ?? [] : []).filter(({ id }) => !pendingInviteIds.has(id))
  const respondEndpoint = myInvitation ? `/api/communities/${group.community_id}/invitations/${myInvitation.id}` : null

  return (
    <>
      <PageHeader title={groupTitle(group, type.name)} description={community?.name}
        actions={
          <div className="flex flex-wrap items-center gap-2">
            <Link href={`/communities/${group.community_id}`} className={buttonVariants({ variant: "outline" })}>Back to community</Link>
            {manager && (
              <ConfirmRecordAction
                endpoint={`/api/communities/${group.community_id}/groups/${groupId}/delete`}
                label="Delete group"
                title="Delete this group?"
                description="The board, group invitations, and join requests will be permanently deleted. Members will stay in the community and can join another group."
              />
            )}
          </div>
        }
      />
      <div className="grid items-start gap-4 xl:grid-cols-[minmax(0,1.4fr)_minmax(18rem,1fr)]">
        <div className="grid min-w-0 gap-4">
          <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <h2 className="font-heading text-lg font-semibold">Members</h2>
              <div className="flex flex-wrap gap-2">
                <Badge variant="secondary">{accessLabels[group.join_policy]}</Badge>
                <Badge variant="secondary">{members.length >= type.valid_from ? "Ready" : group.is_open ? "Recruiting" : "Recruitment closed"}</Badge>
              </div>
            </div>
            <p className="text-sm text-muted-foreground">
              {members.length} of {type.max_members} places filled
              {members.length < type.valid_from && ` · Ready at ${type.valid_from} ${type.valid_from === 1 ? "member" : "members"}`}
              {full && " · Group is full"}
            </p>
            {members.length > 0 && (
              <ul className="divide-y">
                {members.map((member) => (
                  <li className="flex flex-wrap items-center justify-between gap-2 py-2 text-sm" key={member.id}>
                    <Link href={`/communities/${group.community_id}/members/${member.id}`} className="rounded-sm hover:text-primary hover:underline focus-visible:outline-2 focus-visible:outline-ring">
                      {member.display_name}
                    </Link>
                    {member.id === group.leader_member_id && <Badge variant="outline">Leader</Badge>}
                  </li>
                ))}
              </ul>
            )}
            {membership.group_id === groupId && (
              <div className="justify-self-start">
                <MembershipAction communityId={group.community_id} memberId={membership.member_id} action="leave_group" groupId={groupId} />
              </div>
            )}
          </section>

          {canUseBoard && (
            <section className="flex flex-col items-start gap-3 rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Task board</h2>
              {board
                ? <Link href={`/tasks/${groupId}`} className={buttonVariants()}>Open task board</Link>
                : <RecordForm endpoint={`/api/groups/${groupId}/board/activate`} label="Create task board" />}
            </section>
          )}

          {respondEndpoint && (
            <section id="group-invitation" className="grid scroll-mt-20 gap-4 rounded-xl border border-primary/50 bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">You’re invited to this group</h2>
              {group.is_open && !full ? (
                <RecordForm endpoint={respondEndpoint} label="Accept invitation">
                  <input type="hidden" name="decision" value="accepted" />
                  {questions.length > 0 && <p className="text-sm text-muted-foreground">Answer the group questions to accept.</p>}
                  <QuestionFields questions={questions} />
                </RecordForm>
              ) : <p className="text-sm text-muted-foreground">This group is currently closed or full.</p>}
              <RecordForm endpoint={respondEndpoint} label="Decline invitation" variant="outline">
                <input type="hidden" name="decision" value="declined" />
              </RecordForm>
            </section>
          )}

          {!respondEndpoint && !canJoin && questions.length > 0 && (
            <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Group questions</h2>
              <ul className="divide-y">
                {questions.map((question) => (
                  <li key={question.id} className="flex flex-wrap items-baseline justify-between gap-2 py-2 text-sm">
                    <span className="wrap-anywhere">{question.label}</span>
                    <span className="text-muted-foreground">{question.is_required ? "Required" : "Optional"}</span>
                  </li>
                ))}
              </ul>
            </section>
          )}

          {canJoin && (
            <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Join this group</h2>
              {questions.length > 0 && <p className="text-sm text-muted-foreground">Answer the group questions to continue.</p>}
              {status === "rejected" && <p className="text-sm text-muted-foreground">Your last request was declined. You can apply again.</p>}
              <RecordForm endpoint={`/api/groups/${groupId}/join`} label={group.join_policy === "approval" ? "Request to join" : "Join group"}>
                <QuestionFields questions={questions} />
              </RecordForm>
            </section>
          )}
          {!respondEndpoint && !canJoin && membership.group_id !== groupId && !isLeader && (
            <div className="rounded-xl border bg-card p-4 text-sm text-muted-foreground" role="status">
              {membership.group_id ? "You already belong to another group in this community."
                : status === "pending" ? "Your request is waiting for approval."
                : full ? "All places are filled."
                : !group.is_open ? "This group is closed to new members."
                : "Open an invitation link from the group leader to join."}
            </div>
          )}
        </div>

        {canManageGroup && (
          <aside className="grid min-w-0 gap-4">
            {isLeader && (canInvite || pendingInviteIds.size > 0) && (
              <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
                <h2 className="font-heading text-lg font-semibold">Invite members</h2>
                {pendingInviteIds.size > 0 && (
                  <p className="text-sm text-muted-foreground">{pendingInviteIds.size} {pendingInviteIds.size === 1 ? "invitation" : "invitations"} waiting for a reply.</p>
                )}
                {canInvite && (inviteCandidates.length > 0 ? (
                  <RecordForm endpoint={`/api/groups/${groupId}/invitations`} label="Send invitation">
                    <label className={`${fieldClass} w-full`}>Member without a group
                      <select className={selectClass} name="memberId" defaultValue="" required>
                        <option value="">Choose a member</option>
                        {inviteCandidates.map(({ id, display_name }) => <option key={id} value={id}>{display_name}</option>)}
                      </select>
                    </label>
                  </RecordForm>
                ) : <p className="text-sm text-muted-foreground">No other ungrouped members are available to invite.</p>)}
              </section>
            )}
            <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Group access</h2>
              {inviteUrl && <InviteLink key={inviteUrl} href={inviteUrl} />}
              {inviteUrl && <InviteQr href={inviteUrl} />}
              <RecordForm key={`${group.join_policy}-${group.is_open}`} endpoint={accessEndpoint} label="Save access" variant="outline">
                <input type="hidden" name="action" value="settings" />
                <label className={`${fieldClass} w-full`}>How people join<AdmissionSelect value={group.join_policy} /></label>
                <label className={`${fieldClass} w-full`}>Recruitment
                  <select name="recruitment" defaultValue={group.is_open ? "open" : "closed"} className={selectClass}>
                    <option value="open" disabled={full}>Accept new members</option>
                    <option value="closed">Closed to new members</option>
                  </select>
                </label>
              </RecordForm>
              {invite && (
                <RecordForm endpoint={accessEndpoint} label="Replace invitation link" variant="outline">
                  <input type="hidden" name="action" value="rotate" />
                  <p className="text-sm text-muted-foreground">Replacing the link immediately expires the previous one.</p>
                </RecordForm>
              )}
            </section>

            {(group.join_policy === "approval" || requests.length > 0) && (
              <section className="rounded-xl border bg-card p-4 sm:p-5">
                <h2 className="font-heading text-lg font-semibold">Join requests</h2>
                {requests.length ? <ul className="divide-y">
                  {requests.map((request) => (
                    <li className="grid gap-2 py-3" key={request.id}>
                      <p className="break-words font-medium">{request.member?.display_name ?? "Member"}</p>
                      <QuestionAnswers answers={request.answers} labels={questionsById} />
                      <RecordForm endpoint={`/api/groups/${groupId}/requests/${request.id}`} label="Approve" decisions />
                    </li>
                  ))}
                </ul> : <p className="mt-2 text-sm text-muted-foreground">No pending requests.</p>}
              </section>
            )}
          </aside>
        )}
      </div>
    </>
  )
}

