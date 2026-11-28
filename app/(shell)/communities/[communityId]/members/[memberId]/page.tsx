import Link from "next/link"
import { notFound } from "next/navigation"

import { buttonVariants } from "@/components/ui/button"
import { MembershipAction } from "@/features/workspace/membership-action"
import { QuestionAnswers } from "@/features/workspace/question-answers"
import { QuestionFields, type Question } from "@/features/workspace/question-fields"
import { RecordForm } from "@/features/workspace/record-form"
import { PageHeader } from "@/kit/ui-patterns/page-header"
import { ageRanges } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { communityMembership, records, UUID } from "@/lib/database/workspace"
import type { FormAnswer } from "@/lib/form-answers"

type Member = { display_name: string; age_range: string | null; note: string | null; group_id: string | null; role: "owner" | "manager" | "member" }

export default async function Page({ params }: PageProps<"/communities/[communityId]/members/[memberId]">) {
  const { communityId, memberId } = await params
  if (!UUID.test(communityId) || !UUID.test(memberId)) notFound()
  const db = await createClient()
  const membership = await communityMembership(db, communityId)
  if (!membership) notFound()

  const ownProfile = membership.member_id === memberId
  const [memberResult, communityResult, answerResult, questionsResult] = await Promise.all([
    db.from("community_members").select("display_name,age_range,note,group_id,role")
      .eq("community_id", communityId).eq("id", memberId).maybeSingle().overrideTypes<Member>(),
    db.from("communities").select("name,owner_id").eq("id", communityId).single(),
    db.rpc("get_community_member_profile_answers", { p_community_id: communityId, p_member_id: memberId }),
    ownProfile ? db.from("community_questions").select("id,label,answer_type,options,is_required").eq("community_id", communityId)
      .eq("audience", "profile").eq("is_active", true).order("sort_order").overrideTypes<Question[], { merge: false }>() : null,
  ])

  const member = records(memberResult)
  const community = records(communityResult)
  if (!member || !community) notFound()

  const answers = (records(answerResult) as FormAnswer[] | null) ?? []
  const questions = questionsResult ? records(questionsResult) ?? [] : []
  const labels = new Map(questions.map(({ id, label }) => [id, label]))
  const missingIds = [...new Set(answers.map(({ questionId }) => questionId).filter((id) => !labels.has(id)))]
  if (missingIds.length > 0) {
    const earlier = records(await db.from("community_questions").select("id,label")
      .eq("community_id", communityId).eq("audience", "profile").in("id", missingIds)) ?? []
    for (const { id, label } of earlier) labels.set(id, label)
  }

  const showDetails = member.age_range !== "under_18" || ownProfile
  const age = showDetails && member.age_range ? ageRanges[member.age_range as keyof typeof ageRanges] : undefined
  const canLeave = ownProfile && member.role !== "owner" && db.user?.id !== community.owner_id
  const canRemove = !ownProfile && member.role !== "owner" && db.user?.id === community.owner_id
  return (
    <>
      <PageHeader title={member.display_name} description={`${community.name} · Community profile`}
        actions={<Link href={`/communities/${communityId}/members`} className={buttonVariants({ variant: "outline" })}>All members</Link>} />

      <div className="grid max-w-2xl gap-4">
        <section className="grid justify-items-start gap-3 rounded-xl border bg-card p-4 sm:p-5">
          <h2 className="font-heading text-lg font-semibold">Profile</h2>
          {age && <p className="text-sm text-muted-foreground">Age {age}</p>}
          {showDetails && member.note && <p className="text-sm whitespace-pre-wrap wrap-anywhere">{member.note}</p>}
          {member.group_id
            ? <Link href={`/groups/${member.group_id}`} className={buttonVariants({ variant: "outline" })}>Open group</Link>
            : <p className="text-sm text-muted-foreground">Without a group</p>}
          {canLeave && <MembershipAction communityId={communityId} memberId={memberId} action="leave_community" />}
          {canRemove && <MembershipAction communityId={communityId} memberId={memberId} action="remove_member" />}
        </section>

        <section className="grid gap-3 rounded-xl border bg-card p-4 sm:p-5">
          <h2 className="font-heading text-lg font-semibold">Community answers</h2>
          {answers.length > 0 ? <QuestionAnswers answers={answers} labels={labels} />
            : <p className="text-sm text-muted-foreground">No answers to show yet.</p>}
          {ownProfile && questions.length > 0 && (
            <details className="mt-2 border-t pt-3">
              <summary className="cursor-pointer text-sm font-medium">Edit your answers</summary>
              <div className="mt-3">
                <RecordForm endpoint={`/api/communities/${communityId}/profile`} label="Save answers">
                  <QuestionFields key={JSON.stringify(answers)} questions={questions} answers={answers} profile />
                </RecordForm>
              </div>
            </details>
          )}
        </section>
      </div>
    </>
  )
}
