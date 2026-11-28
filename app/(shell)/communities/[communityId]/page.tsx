import Link from "next/link"
import { notFound } from "next/navigation"

import { Badge } from "@/components/ui/badge"
import { buttonVariants } from "@/components/ui/button"
import { Input } from "@/components/ui/input"
import { AdmissionSelect, fieldClass } from "@/features/workspace/admission-fields"
import { Banner } from "@/features/workspace/banner-input"
import { ConfirmRecordAction } from "@/features/workspace/confirm-record-action"
import { GroupPlacement } from "@/features/workspace/group-placement"
import { QuestionAnswers } from "@/features/workspace/question-answers"
import { QuestionSettings } from "@/features/workspace/question-settings"
import { InviteQr } from "@/features/workspace/invite-qr"
import { InviteLink } from "@/features/workspace/invite-link"
import { ExtraQuestions } from "@/features/workspace/question-editor"
import { QuestionFields, type Question } from "@/features/workspace/question-fields"
import { RecordForm } from "@/features/workspace/record-form"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { accessLabels, ageRanges, communityTextColor, type AccessPolicy } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import type { FormAnswer } from "@/lib/form-answers"
import { categoryLabel, communityMembership, groupTitle, records, UUID, type Community, type Group } from "@/lib/database/workspace"

type GroupType = {
  id: string
  name: string
  naming_mode: "optional" | "numbered"
  min_members: number
  max_members: number
  icon: string
  color: string
  banner_path: string | null
  creator_extra_question_limit: number
}
type CommunityDetails = Community & { access_policy: AccessPolicy; banner_path: string | null; accent_color: string }
type UngroupedMember = { id: string; display_name: string }
type Request = { id: string; display_name: string; age_range: string | null; note: string | null; profile_answers: FormAnswer[] }
type CommunityQuestion = Question & { audience: "shared" | "profile" }
type GroupInvitation = { id: string; group_id: string }

export default async function Page({ params }: PageProps<"/communities/[communityId]">) {
  const { communityId } = await params
  if (!UUID.test(communityId)) notFound()
  const db = await createClient()
  const membership = await communityMembership(db, communityId)
  if (!membership) notFound()

  const [communityResult, groupResult, typeResult, questionResult, roleResult, ungroupedResult, invitationsResult] = await Promise.all([
    db.from("communities").select("id,name,category,category_detail,owner_id,access_policy,banner_path,accent_color")
      .eq("id", communityId).maybeSingle().overrideTypes<CommunityDetails>(),
    db.from("community_groups").select("id,name,group_number,community_id,group_type_id,leader_member_id,is_open,join_policy")
      .eq("community_id", communityId).order("group_number").overrideTypes<Group[]>(),
    db.from("community_group_types").select("id,name,naming_mode,min_members,max_members,icon,color,banner_path,creator_extra_question_limit")
      .eq("community_id", communityId).order("sort_order").overrideTypes<GroupType[]>(),
    db.from("community_questions").select("id,group_type_id,audience,label,answer_type,options,is_required")
      .eq("community_id", communityId).eq("is_active", true).order("sort_order").overrideTypes<CommunityQuestion[], { merge: false }>(),
    db.from("community_members").select("role").eq("id", membership.member_id).single(),
    db.from("community_members").select("id,display_name").eq("community_id", communityId).is("group_id", null)
      .order("display_name").order("id").overrideTypes<UngroupedMember[]>(),
    db.from("community_group_invitations").select("id,group_id").eq("member_id", membership.member_id)
      .eq("status", "pending").order("created_at", { ascending: false }).overrideTypes<GroupInvitation[]>(),
  ])
  const community = records(communityResult)
  if (!community) notFound()

  const groups = records(groupResult) ?? []
  const types = records(typeResult) ?? []
  const questions = records(questionResult) ?? []
  const ungrouped = records(ungroupedResult) ?? []
  const profileQuestions = questions.filter(({ audience }) => audience === "profile")
  const groupById = new Map(groups.map((group) => [group.id, group]))
  const invitations = (records(invitationsResult) ?? []).flatMap((invitation) => {
    const group = groupById.get(invitation.group_id)
    return group ? [{ id: invitation.id, group }] : []
  })
  const questionsByType = new Map(types.map(({ id }) => [id, questions.filter((question) => question.group_type_id === id)]))
  const owner = community.owner_id === db.user?.id
  const manager = owner || records(roleResult)?.role === "manager"
  const [inviteResult, requestResult] = await Promise.all([
    owner ? db.from("communities").select("invite_token").eq("id", communityId).single() : null,
    manager ? db.from("community_membership_requests").select("id,display_name,age_range,note,profile_answers").eq("community_id", communityId)
      .eq("status", "pending").order("created_at").overrideTypes<Request[]>() : null,
  ])
  const invite = inviteResult ? records(inviteResult) : null
  const inviteUrl = invite?.invite_token ? new URL(`/c/${invite.invite_token}`, process.env.APP_URL).href : null
  const requests = requestResult ? records(requestResult) ?? [] : []
  const profileLabels = new Map(profileQuestions.map(({ id, label }) => [id, label]))
  const earlierIds = [...new Set(requests.flatMap(({ profile_answers }) => profile_answers)
    .map(({ questionId }) => questionId).filter((id) => !profileLabels.has(id)))]
  if (earlierIds.length > 0) {
    const earlier = records(await db.from("community_questions").select("id,label")
      .eq("community_id", communityId).eq("audience", "profile").in("id", earlierIds)) ?? []
    for (const { id, label } of earlier) profileLabels.set(id, label)
  }
  const accessEndpoint = `/api/communities/${communityId}/access`
  const typeById = new Map(types.map((type) => [type.id, type]))

  return (
    <>
      <PageHeader title={community.name} description={categoryLabel(community.category, community.category_detail)}
        actions={
          <div className="flex flex-wrap items-center gap-2">
            <Badge variant="secondary">{accessLabels[community.access_policy]}</Badge>
            <Link href={`/communities/${communityId}/members`} className={buttonVariants({ variant: "outline" })}>All members</Link>
            <Link href={`/communities/${communityId}/members/${membership.member_id}`} className={buttonVariants({ variant: "outline" })}>My profile</Link>
            {owner && (
              <ConfirmRecordAction
                endpoint={`/api/communities/${communityId}/delete`}
                label="Delete community"
                title="Delete this community?"
                description="The community, its groups and boards, memberships, and invitations will be permanently deleted. Member accounts will remain active."
              >
                <label className={`${fieldClass} w-full`}>
                  Type DELETE to confirm
                  <Input name="confirmation" required pattern="DELETE" autoComplete="off" />
                </label>
              </ConfirmRecordAction>
            )}
          </div>
        } />
      {community.banner_path && <Banner path={community.banner_path} />}

      <div className="grid items-start gap-4 xl:grid-cols-[minmax(0,1.5fr)_minmax(18rem,1fr)]">
        <div className="grid min-w-0 gap-4">
          <section className="rounded-xl border bg-card p-4 sm:p-5" style={{ borderTopColor: community.accent_color, borderTopWidth: 3 }}>
            <h2 className="mb-2 font-heading text-lg font-semibold">Groups</h2>
            {groups.length ? (
              <ul className="divide-y">
                {groups.map((group) => {
                  const type = typeById.get(group.group_type_id)
                  return (
                    <li key={group.id}>
                      <Link href={`/groups/${group.id}`} className="flex flex-wrap items-center justify-between gap-2 rounded-md py-3 focus-visible:outline-2 focus-visible:outline-ring hover:text-primary">
                        <span className="flex min-w-0 items-center gap-2 font-medium">
                          {type && <span aria-hidden className="grid size-7 shrink-0 place-items-center rounded-md" style={{ backgroundColor: type.color, color: communityTextColor(type.color) }}>{type.icon}</span>}
                          <span className="wrap-anywhere">{groupTitle(group, type?.name)}</span>
                        </span>
                        <Badge variant="secondary">{membership.group_id === group.id ? "Your group" : group.is_open ? accessLabels[group.join_policy] : "Recruitment closed"}</Badge>
                      </Link>
                    </li>
                  )
                })}
              </ul>
            ) : <p className="text-sm text-muted-foreground">No groups yet. Choose a group type below to create the first one.</p>}
          </section>

          {invitations.length > 0 && (
            <section className="grid gap-2 rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Group invitations</h2>
              <ul className="divide-y">
                {invitations.map(({ id, group }) => (
                  <li key={id}>
                    <Link href={`/groups/${group.id}#group-invitation`} className="flex flex-wrap items-center justify-between gap-2 rounded-md py-3 hover:text-primary focus-visible:outline-2 focus-visible:outline-ring">
                      <span className="font-medium">{groupTitle(group, typeById.get(group.group_type_id)?.name)}</span>
                      <Badge variant="secondary">Respond</Badge>
                    </Link>
                  </li>
                ))}
              </ul>
            </section>
          )}

          {!membership.group_id && types.length > 0 && (
            <section className="grid gap-3">
              <h2 className="font-heading text-lg font-semibold">Create a group</h2>
              {types.map((type) => (
                <details key={type.id} className="rounded-xl border bg-card p-4 sm:p-5">
                  <summary className="cursor-pointer rounded-sm font-medium focus-visible:outline-2 focus-visible:outline-ring">
                    {type.icon} {type.name} <span className="text-sm font-normal text-muted-foreground">· {type.min_members === type.max_members ? `Exactly ${type.max_members}` : `${type.min_members}–${type.max_members}`} members</span>
                  </summary>
                  <div className="mt-4 grid gap-4">
                    {type.banner_path && <Banner path={type.banner_path} />}
                    <RecordForm endpoint={`/api/communities/${community.id}/groups`} label="Create group">
                      <input type="hidden" name="groupTypeId" value={type.id} />
                      {type.naming_mode === "numbered" ? <input type="hidden" name="name" value="" /> : (
                        <label className={`${fieldClass} w-full`}>Group name<Input name="name" maxLength={60} required /></label>
                      )}
                      <label className={`${fieldClass} w-full`}>How people join<AdmissionSelect value="approval" /></label>
                      <QuestionFields questions={questionsByType.get(type.id) ?? []} />
                      {type.creator_extra_question_limit > 0 && <ExtraQuestions limit={type.creator_extra_question_limit} />}
                    </RecordForm>
                  </div>
                </details>
              ))}
            </section>
          )}
        </div>

        <aside className="grid min-w-0 gap-4">
          <section aria-labelledby="ungrouped-members" className="rounded-xl border bg-card p-4 sm:p-5">
            <div className="flex items-center justify-between gap-2">
              <h2 id="ungrouped-members" className="font-heading text-lg font-semibold">Members without a group</h2>
              <Badge variant="secondary">{ungrouped.length}</Badge>
            </div>
            {ungrouped.length > 0 ? (
              <ul className="mt-2 max-h-[22rem] divide-y overflow-y-auto">
                {ungrouped.map((member) => (
                  <li key={member.id} className="flex items-center justify-between gap-2 py-2 text-sm">
                    <Link href={`/communities/${communityId}/members/${member.id}`} className="wrap-anywhere rounded-sm hover:text-primary hover:underline focus-visible:outline-2 focus-visible:outline-ring">
                      {member.display_name}
                    </Link>
                    {member.id === membership.member_id && <Badge variant="outline">You</Badge>}
                  </li>
                ))}
              </ul>
            ) : <p className="mt-2 text-sm text-muted-foreground">Everyone in this community has joined a group.</p>}
          </section>

          {manager && <GroupPlacement communityId={communityId} />}

          {manager && (
            <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Community questions</h2>
              <p className="text-sm text-muted-foreground">People answer when they join. Members can read those answers on community profiles.</p>
              <details className="rounded-lg border p-3">
                <summary className="cursor-pointer text-sm font-medium">Edit community form</summary>
                <div className="mt-3">
                  <QuestionSettings key={JSON.stringify(profileQuestions)}
                    endpoint={`/api/communities/${communityId}/questions`} questions={profileQuestions} extraQuestionLimit={null} />
                </div>
              </details>
            </section>
          )}

          {manager && types.length > 0 && (
            <section aria-labelledby="manage-questions" className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
              <div>
                <h2 id="manage-questions" className="font-heading text-lg font-semibold">Manage group questions</h2>
                <p className="mt-1 text-sm text-muted-foreground">Shared questions appear when people create or join a group of that type.</p>
              </div>
              {types.map((type) => {
                const questions = questionsByType.get(type.id) ?? []
                return (
                  <details key={type.id} className="rounded-lg border p-3">
                    <summary className="cursor-pointer rounded-sm text-sm font-medium focus-visible:outline-2 focus-visible:outline-ring">
                      {type.name} <span className="font-normal text-muted-foreground">· {questions.length} {questions.length === 1 ? "question" : "questions"}</span>
                    </summary>
                    <div className="mt-3">
                      <QuestionSettings
                        key={JSON.stringify([type.creator_extra_question_limit, questions])}
                        endpoint={`/api/communities/${communityId}/group-types/${type.id}/questions`}
                        questions={questions}
                        extraQuestionLimit={type.creator_extra_question_limit}
                      />
                    </div>
                  </details>
                )
              })}
            </section>
          )}

          {inviteUrl && (
            <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Community invitation</h2>
              <InviteLink key={inviteUrl} href={inviteUrl} />
              <InviteQr href={inviteUrl} />
              <details>
                <summary className="cursor-pointer text-sm font-medium">Invitation settings</summary>
                <div className="mt-3 grid gap-4">
                  <RecordForm endpoint={accessEndpoint} label="Save access" variant="outline">
                    <input type="hidden" name="action" value="settings" />
                    <label className={`${fieldClass} w-full`}>Community access<AdmissionSelect value={community.access_policy} /></label>
                  </RecordForm>
                  <RecordForm endpoint={accessEndpoint} label="Replace invitation link" variant="outline">
                    <input type="hidden" name="action" value="rotate" />
                    <p className="text-sm text-muted-foreground">Replacing the link immediately expires the previous one.</p>
                  </RecordForm>
                </div>
              </details>
            </section>
          )}

          {manager && (community.access_policy === "approval" || requests.length > 0) && (
            <section className="rounded-xl border bg-card p-4 sm:p-5">
              <h2 className="font-heading text-lg font-semibold">Membership requests</h2>
              {requests.length ? (
                <ul className="divide-y">
                  {requests.map((request) => (
                    <li className="grid gap-2 py-3" key={request.id}>
                      <p className="break-words font-medium">{request.display_name}</p>
                      {request.age_range && request.age_range in ageRanges && (
                        <p className="text-sm text-muted-foreground">Age {ageRanges[request.age_range as keyof typeof ageRanges]}</p>
                      )}
                      {request.note && <p className="break-words text-sm text-muted-foreground">{request.note}</p>}
                      <QuestionAnswers answers={request.profile_answers} labels={profileLabels} />
                      <RecordForm endpoint={`/api/communities/${communityId}/requests/${request.id}`} label="Approve" decisions />
                    </li>
                  ))}
                </ul>
              ) : <p className="mt-2 text-sm text-muted-foreground">No pending requests.</p>}
            </section>
          )}
        </aside>
      </div>
    </>
  )
}
