import Link from "next/link"
import { notFound } from "next/navigation"

import { buttonVariants } from "@/components/ui/button"
import { CommunityProfileFields } from "@/features/workspace/admission-fields"
import { InvitationFrame, InvitationSignIn } from "@/features/workspace/invitation-frame"
import { QuestionFields, type Question } from "@/features/workspace/question-fields"
import { RecordForm } from "@/features/workspace/record-form"
import type { AccessPolicy } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { communityMembership, records } from "@/lib/database/workspace"
import { COMMUNITY_TOKEN } from "@/lib/invitations"

type GroupInvitation = {
  id: string
  communityId: string
  communityName: string
  communityToken: string | null
  communityAccessPolicy: AccessPolicy
  profileQuestions: Question[]
  groupName: string | null
  groupNumber?: number
  isOpen: boolean
  memberCount: number
  groupType: { name: string; max: number }
  questions: Question[]
}

export default async function Page({ params }: PageProps<"/g/[token]">) {
  const { token: rawToken } = await params
  if (!COMMUNITY_TOKEN.test(rawToken)) notFound()
  const token = rawToken.toLowerCase()
  const db = await createClient()
  const invite = records(await db.rpc("get_group_invitation", { p_token: token })) as GroupInvitation | null
  if (!invite?.id) notFound()

  const membership = db.user ? await communityMembership(db, invite.communityId) : null
  const title = invite.groupName || (invite.groupNumber ? `${invite.groupType.name} ${invite.groupNumber}` : invite.groupType.name)
  const full = invite.memberCount >= invite.groupType.max

  return (
    <InvitationFrame title={title} subtitle={`Group invitation · ${invite.communityName}`}>
      <p className="text-sm text-muted-foreground">{invite.memberCount} of {invite.groupType.max} places filled</p>
      {membership?.group_id === invite.id ? (
        <div><Link href={`/groups/${invite.id}`} className={buttonVariants()}>Open group</Link></div>
      ) : membership?.group_id ? (
        <div className="grid justify-items-start gap-3">
          <p className="text-sm">You already belong to a group in this community.</p>
          <Link href={`/groups/${membership.group_id}`} className={buttonVariants({ variant: "outline" })}>Open your group</Link>
        </div>
      ) : full || !invite.isOpen ? (
        <p className="rounded-lg bg-muted p-3 text-sm">{full ? "This group is full." : "This group is closed to new members."}</p>
      ) : !membership && invite.communityAccessPolicy === "approval" && invite.communityToken ? (
        <div className="grid justify-items-start gap-3">
          <p className="text-sm">This community must approve your membership before you join its groups.</p>
          <Link href={`/c/${invite.communityToken}?group=${token}`} className={buttonVariants()}>Request community membership</Link>
        </div>
      ) : db.user ? (
        <RecordForm endpoint="/api/groups/invitations/accept" label="Accept invitation">
          <input type="hidden" name="token" value={token} />
          {!membership && (
            <>
              <p className="text-sm text-muted-foreground">Accepting also makes you a member of {invite.communityName}.</p>
              <CommunityProfileFields name={db.user.name.slice(0, 60)} />
              {invite.profileQuestions?.length > 0 && (
                <fieldset className="grid w-full gap-4 border-t pt-3">
                  <legend className="font-heading font-semibold">Community questions</legend>
                  <QuestionFields questions={invite.profileQuestions} profile />
                </fieldset>
              )}
            </>
          )}
          {invite.questions.length > 0 && (
            <fieldset className="grid w-full gap-4 border-t pt-3">
              <legend className="font-heading font-semibold">Group questions</legend>
              <QuestionFields questions={invite.questions} />
            </fieldset>
          )}
        </RecordForm>
      ) : <InvitationSignIn next={`/g/${token}`} />}
    </InvitationFrame>
  )
}

