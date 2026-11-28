import Link from "next/link"
import { notFound } from "next/navigation"

import { Badge } from "@/components/ui/badge"
import { buttonVariants } from "@/components/ui/button"
import { CommunityProfileFields } from "@/features/workspace/admission-fields"
import { Banner } from "@/features/workspace/banner-input"
import { InvitationFrame, InvitationSignIn } from "@/features/workspace/invitation-frame"
import { QuestionFields, type Question } from "@/features/workspace/question-fields"
import { RecordForm } from "@/features/workspace/record-form"
import { accessLabels, type AccessPolicy } from "@/lib/community-input"
import { createClient } from "@/lib/database/server"
import { categoryLabel, records } from "@/lib/database/workspace"
import { COMMUNITY_TOKEN } from "@/lib/invitations"

type Invitation = {
  id: string
  name: string
  category: string
  categoryDetail: string | null
  accessPolicy: AccessPolicy
  bannerPath: string | null
  profileQuestions: Question[]
  groupTypes: { id: string; name: string; icon: string; min: number; max: number }[]
}

export default async function Page({ params, searchParams }: PageProps<"/c/[token]">) {
  const { token: rawToken } = await params
  if (!COMMUNITY_TOKEN.test(rawToken)) notFound()
  const token = rawToken.toLowerCase()
  const { group } = await searchParams
  const groupToken = typeof group === "string" && COMMUNITY_TOKEN.test(group) ? group.toLowerCase() : null
  const returnPath = `/c/${token}${groupToken ? `?group=${groupToken}` : ""}`
  const db = await createClient()
  const data = records(await db.rpc("get_community_invitation", { p_token: token })) as Invitation | null
  if (!data?.id) notFound()

  const status = db.user ? records(await db.rpc("get_my_community_invite_status", { p_token: token })
    .overrideTypes<string, { merge: false }>()) : null

  return (
    <InvitationFrame title={data.name} subtitle="Community invitation">
      {data.bannerPath && <Banner path={data.bannerPath} />}
      <div className="flex flex-wrap items-center gap-2">
        <span className="text-sm text-muted-foreground">{categoryLabel(data.category, data.categoryDetail)}</span>
        <Badge variant="secondary">{accessLabels[data.accessPolicy]}</Badge>
      </div>
      <div>
        <h2 className="mb-2 text-sm font-semibold">Group types</h2>
        <ul className="divide-y border-y">
          {data.groupTypes.map((type) => (
            <li key={type.id} className="flex flex-wrap justify-between gap-2 py-2 text-sm">
              <span>{type.icon} {type.name}</span>
              <span className="text-muted-foreground">{type.min === type.max ? `Exactly ${type.max}` : `${type.min}–${type.max}`} members</span>
            </li>
          ))}
        </ul>
      </div>
      {status === "member" ? (
        <div className="flex flex-wrap gap-2">
          <Link href={`/communities/${data.id}`} className={buttonVariants()}>Open community</Link>
          {groupToken && <Link href={`/g/${groupToken}`} className={buttonVariants({ variant: "outline" })}>Return to group invitation</Link>}
        </div>
      ) : status === "pending" ? (
        <p className="rounded-lg bg-muted p-3 text-sm" role="status">Your request is waiting for approval.</p>
      ) : db.user ? (
        <div className="grid gap-3">
          {status === "rejected" && <p className="text-sm text-muted-foreground">Your last request was declined. You can apply again below.</p>}
          <RecordForm endpoint="/api/communities/join" label={data.accessPolicy === "approval" ? "Request to join" : "Accept invitation"}>
            <input type="hidden" name="token" value={token} />
            <CommunityProfileFields name={db.user.name.slice(0, 60)} />
            {data.profileQuestions?.length > 0 && (
              <fieldset className="grid w-full gap-4 border-t pt-3">
                <legend className="font-heading font-semibold">Community questions</legend>
                <QuestionFields questions={data.profileQuestions} profile />
              </fieldset>
            )}
          </RecordForm>
        </div>
      ) : <InvitationSignIn next={returnPath} />}
    </InvitationFrame>
  )
}

